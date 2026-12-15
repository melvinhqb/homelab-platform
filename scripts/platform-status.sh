#!/usr/bin/env bash
# Check the platform the way it is used, from this workstation, and say what
# to do for each problem found. Run by `make rebuild` (with --wait) and by
# `make status` at any time.
#
#   --wait   first wait until ArgoCD has deployed every application, then
#            restart argocd-server once (it must start after Authelia for
#            the ArgoCD login with Authelia to work)
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/homelab.yaml}
domain=home.melvinhqb.com
timeout=${STATUS_TIMEOUT:-1200}

if [ -t 1 ]; then ok=$'\e[32m✔\e[0m'; ko=$'\e[31m✘\e[0m'; warn=$'\e[33m!\e[0m'; else ok=OK; ko=KO; warn=!!; fi
todo=()
pass() { echo " $ok $1"; }
fail() { echo " $ko $1"; todo+=("$2"); }
# <value> <expected glob pattern> <ok message> <failure message> <what to do>
expect() {
  # shellcheck disable=SC2053 # $2 is a pattern on purpose
  if [[ $1 == $2 ]]; then pass "$3"; else fail "$4" "$5"; fi
}
note() { echo " $warn $1"; todo+=("$2"); }

apps_not_ready() {
  kubectl -n argocd get applications -o json 2>/dev/null | jq -r '.items[]
    | select(.status.sync.status != "Synced" or .status.health.status != "Healthy")
    | "\(.metadata.name) (\(.status.sync.status // "?")/\(.status.health.status // "?"))"'
}

if [ "${1:-}" = "--wait" ]; then
  echo "Waiting for ArgoCD to deploy every application (at most $((timeout / 60)) min)..."
  start=$SECONDS
  while :; do
    pending=$(apps_not_ready)
    count=$(kubectl -n argocd get applications --no-headers 2>/dev/null | wc -l)
    # root, then the apps it creates: wait until they exist and are ready.
    if [ "$count" -gt 1 ] && [ -z "$pending" ]; then break; fi
    if [ $((SECONDS - start)) -ge "$timeout" ]; then
      echo "Still not ready after $((timeout / 60)) min: checking anyway."
      break
    fi
    echo "  $(date +%H:%M:%S) waiting for: $(echo "${pending:-the applications}" | tr '\n' ' ')"
    sleep 30
  done
  echo "Restarting argocd-server, so it picks up the Authelia login..."
  kubectl -n argocd rollout restart deploy/argocd-server >/dev/null
  kubectl -n argocd rollout status deploy/argocd-server --timeout=180s >/dev/null
fi

echo
echo "Cluster"
not_ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 != "Ready" {print $1}')
if ! kubectl get nodes >/dev/null 2>&1; then
  fail "cluster unreachable" "Check the VMs in Proxmox, then KUBECONFIG ($KUBECONFIG); make rebuild recreates everything."
  printf '\nTo do:\n'; printf '  - %s\n' "${todo[@]}"; exit 1
elif [ -n "$not_ready" ]; then
  fail "nodes not ready: $not_ready" "kubectl describe node <name>; make ansible reconfigures the VMs."
else
  pass "nodes ready ($(kubectl get nodes --no-headers | wc -l))"
fi
pending=$(apps_not_ready)
if [ -z "$pending" ]; then
  pass "ArgoCD applications synced and healthy"
else
  fail "applications not ready: $(echo "$pending" | tr '\n' ' ')" \
    "Open https://argocd.$domain (or make argocd-ui) and look at the failing application's events."
fi

echo
echo "Names and certificate"
nodes=$(kubectl get nodes -o jsonpath='{.items[*].status.addresses[?(@.type=="InternalIP")].address}')
for name in "$domain" "auth.$domain" "argocd.$domain" "pve.$domain"; do
  ip=$(getent hosts "$name" | awk '{print $1; exit}')
  if [ -n "$ip" ] && [[ " $nodes " == *" $ip "* ]]; then
    pass "$name -> $ip"
  else
    fail "$name -> ${ip:-no answer} (expected a node: $nodes)" \
      "DNS: make tf-apply recreates the records (terraform/dns.tf); the workstation or router may cache the old answer up to 5 min."
  fi
done
cert=$(kubectl -n kube-system get certificate home-wildcard -o json 2>/dev/null |
  jq -r '[(.status.conditions[]? | select(.type == "Ready").status), .spec.issuerRef.name] | join(" ")')
if [ "$cert" = "True letsencrypt" ]; then
  pass "Let's Encrypt certificate ready"
else
  fail "certificate not ready ($cert)" \
    "kubectl -n kube-system describe certificate home-wildcard; see docs/runbooks/lan-dns.md (TLS)."
fi

echo
echo "Services"
http() { curl -s -o /dev/null --max-time 10 -w '%{http_code} %{redirect_url}' "$@"; }
r=$(http "https://$domain/")
expect "$r" "302 https://auth.$domain/*" "Homepage asks for the Authelia login" "Homepage: $r" \
  "Check the homepage and authelia applications in ArgoCD."
r=$(curl -s --max-time 10 "https://auth.$domain/api/health")
expect "$r" "*OK*" "Authelia up" "Authelia: ${r:-no answer}" \
  "kubectl -n authelia logs deploy/authelia (see docs/runbooks/authelia.md)."
r=$(http "https://argocd.$domain/auth/login")
expect "$r" "303 https://auth.$domain/*" "ArgoCD logs in with Authelia" "ArgoCD login with Authelia: $r" \
  "kubectl -n argocd rollout restart deploy/argocd-server (it must start after Authelia)."
r=$(curl -s --max-time 10 -X POST "https://pve.$domain/api2/json/access/openid/auth-url" \
  --data-urlencode realm=authelia --data-urlencode "redirect-url=https://pve.$domain" | jq -r '.data // empty' 2>/dev/null)
expect "$r" "https://auth.$domain/*" "Proxmox logs in with Authelia" "Proxmox login with Authelia: not configured or unreachable" \
  "make proxmox-sso (configures the realm on the Proxmox host)."

widgets=$(kubectl -n homepage exec deploy/homepage -- node -e '
const h = {headers: {host: "'"$domain"'"}};
const w = {ArgoCD: "group=Les%20coulisses&service=ArgoCD&index=0&endpoint=applications",
  Proxmox: "group=Les%20coulisses&service=Proxmox&index=0&endpoint=cluster/resources",
  Traefik: "group=Les%20coulisses&service=Traefik&index=0&endpoint=overview"};
Promise.all(Object.entries(w).map(([n, q]) => fetch("http://localhost:3000/api/services/proxy?" + q, h)
  .then(r => n + "=" + r.status).catch(() => n + "=error"))).then(x => console.log(x.join(" ")))' 2>/dev/null)
for w in ArgoCD Proxmox Traefik; do
  code=$(echo "$widgets" | grep -oE "$w=[^ ]+" | cut -d= -f2)
  if [ "$code" = 200 ]; then pass "Homepage widget $w"; continue; fi
  case $w in
    ArgoCD) hint="make homepage-argocd-token (the ArgoCD signing key changed), then commit the secret." ;;
    Proxmox) hint="Proxmox token homepage@pve: see docs/runbooks/homepage.md (Create the API tokens)." ;;
    *) hint="kubectl -n homepage logs deploy/homepage" ;;
  esac
  fail "Homepage widget $w: ${code:-no answer}" "$hint"
done

echo
echo "Saved state"
factors=$(kubectl -n authelia exec deploy/authelia -- sh -c '
  n=0; for k in totp webauthn; do
    authelia storage user $k export --config /config/configuration.yml --file /tmp/$k.yml >/dev/null 2>&1 &&
      n=$((n + $(grep -c "username:" /tmp/$k.yml))); rm -f /tmp/$k.yml
  done; echo $n' 2>/dev/null | cat)
if [ "${factors:-0}" -gt 0 ]; then
  pass "Authelia: $factors second factor(s) registered"
else
  note "Authelia: no second factor registered" \
    "At the first login on https://$domain, register a TOTP app or a passkey (code sent by email), then run make state-export."
fi
scripts/state-export.sh --check >/dev/null 2>&1
case $? in
  0) pass "state/ matches the cluster (a rebuild keeps tokens, certificate and second factors)" ;;
  1) note "state/ is out of date" "make state-export, then commit state/ (branch + PR)." ;;
  *) note "state/ could not be compared" "make state-export" ;;
esac

echo
if [ ${#todo[@]} -eq 0 ]; then
  echo "Everything works. Start page: https://$domain"
  exit 0
fi
echo "To do:"
printf '  - %s\n' "${todo[@]}"
exit 1
