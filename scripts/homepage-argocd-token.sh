#!/usr/bin/env bash
# Create a new API token for the ArgoCD `homepage` account (read-only) and
# write it, encrypted, into platform/homepage/secret.sops.yaml. Only needed
# when the ArgoCD signing key was lost (rebuild without state/): the token is
# never shown. Commit the secret afterwards (branch + PR).
set -euo pipefail

cd "$(dirname "$0")/.."
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/homelab.yaml}
port=18080

pass=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d) || true
if [ -z "$pass" ]; then
  echo "No argocd-initial-admin-secret: the admin password was changed or the secret deleted." >&2
  exit 1
fi

kubectl -n argocd port-forward svc/argocd-server "$port:443" >/dev/null 2>&1 &
pf=$!
trap 'kill $pf 2>/dev/null' EXIT
for _ in $(seq 20); do
  curl -sk -o /dev/null "https://localhost:$port/healthz" && break
  sleep 1
done

session=$(curl -sk "https://localhost:$port/api/v1/session" \
  -d "$(jq -n --arg p "$pass" '{username: "admin", password: $p}')" | jq -r '.token // empty')
[ -n "$session" ] || { echo "ArgoCD admin login failed." >&2; exit 1; }

token=$(curl -sk -X POST -H "Authorization: Bearer $session" \
  "https://localhost:$port/api/v1/account/homepage/token" -d '{"name":"homepage"}' | jq -r '.token // empty')
[ -n "$token" ] || { echo "Token creation failed: is accounts.homepage declared in argocd-cm?" >&2; exit 1; }

sops set platform/homepage/secret.sops.yaml '["stringData"]["HOMEPAGE_VAR_ARGOCD_TOKEN"]' "$(jq -n --arg t "$token" '$t')"
echo "New token written to platform/homepage/secret.sops.yaml."
echo "Commit it (branch + PR); ArgoCD restarts Homepage with it once merged."
echo "Then run make state-export, so the next rebuild keeps this token."
