#!/usr/bin/env bash
# Snapshot, from the running cluster, the state a rebuild must keep, into the
# SOPS-encrypted files of state/ (restored by `make bootstrap`, see
# state/README.md). Run with `make state-export`, then commit the changes.
#
#   scripts/state-export.sh           write the files that changed
#   scripts/state-export.sh --check   write nothing; exit 1 if state/ is out
#                                     of date, 2 if the cluster is unreachable
#
#  - state/argocd-secret.sops.yaml      ArgoCD signing key and API token list:
#                                       the Homepage widget token stays valid.
#  - state/home-wildcard-tls.sops.yaml  Let's Encrypt certificate: no new
#                                       request (and no rate limit) on rebuild.
#  - state/authelia-seed.sops.yaml      Second factors (TOTP, passkeys) and
#                                       OIDC identifiers of the Authelia users.
set -euo pipefail

cd "$(dirname "$0")/.."
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/homelab.yaml}
check=false
[ "${1:-}" = "--check" ] && check=true
umask 077

if ! kubectl get --request-timeout=10s namespace argocd >/dev/null 2>&1; then
  echo "Cluster unreachable (KUBECONFIG=$KUBECONFIG): nothing to export." >&2
  exit 2
fi
outdated=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# JSON manifest on stdin -> YAML on stdout.
to_yaml() { python3 -c 'import sys, json, yaml; yaml.safe_dump(json.load(sys.stdin), sys.stdout, sort_keys=False)'; }
# YAML on stdin -> canonical JSON, to compare two manifests.
to_canonical() { python3 -c 'import sys, json, yaml; print(json.dumps(yaml.safe_load(sys.stdin), sort_keys=True))'; }

# Write a plain Secret manifest to its encrypted file, never in clear in the repo.
# Unchanged content keeps the existing file: SOPS would produce a new
# ciphertext, hence a pointless diff, on every run.
encrypt() { # <plain file> <target>
  if [ -f "$2" ] && cmp -s <(sops -d "$2" | to_canonical) <(to_canonical < "$1"); then
    echo "  up to date $2"
    return
  fi
  if $check; then
    echo "  OUT OF DATE $2"; outdated=1
    return
  fi
  sops --encrypt --filename-override "$2" "$1" > "$2.new" && mv "$2.new" "$2"
  echo "  wrote $2"
}

echo "ArgoCD signing key and API tokens"
kubectl -n argocd get secret argocd-secret -o json | jq '{
  apiVersion: "v1", kind: "Secret",
  metadata: {name: "argocd-secret", namespace: "argocd",
    labels: {"app.kubernetes.io/name": "argocd-secret", "app.kubernetes.io/part-of": "argocd"}},
  type: "Opaque",
  # Only what must survive: the signing key and the API token lists. The
  # admin password and the server certificate are created anew.
  stringData: (.data
    | with_entries(select(.key == "server.secretkey" or (.key | test("^accounts\\..*\\.tokens$"))))
    | map_values(@base64d))
}' | to_yaml > "$tmp/argocd.yaml"
encrypt "$tmp/argocd.yaml" state/argocd-secret.sops.yaml

echo "Let's Encrypt certificate"
kubectl -n kube-system get secret home-wildcard-tls -o json | jq '{
  apiVersion: "v1", kind: "Secret",
  metadata: {name: .metadata.name, namespace: .metadata.namespace,
    labels: .metadata.labels,
    # cert-manager adopts the restored Secret only if these still match.
    annotations: (.metadata.annotations | with_entries(select(.key | startswith("cert-manager.io/"))))},
  type: .type,
  stringData: (.data | map_values(@base64d))
}' | to_yaml > "$tmp/tls.yaml"
encrypt "$tmp/tls.yaml" state/home-wildcard-tls.sops.yaml

echo "Authelia second factors and OIDC identifiers"
for kind in totp webauthn identifiers; do
  # "no data to export" is fine: nothing of this kind registered yet.
  # Through `cat`: a snap-installed kubectl may not write to a file in /tmp.
  if kubectl -n authelia exec deploy/authelia -- sh -c \
      "authelia storage user $kind export --config /config/configuration.yml --file /tmp/$kind.yml >/dev/null 2>&1 && cat /tmp/$kind.yml; rm -f /tmp/$kind.yml" \
      | cat > "$tmp/$kind.yml" && [ -s "$tmp/$kind.yml" ]; then
    echo "  $kind: exported"
  else
    rm -f "$tmp/$kind.yml"; echo "  $kind: nothing registered"
  fi
done
python3 - "$tmp" > "$tmp/authelia.yaml" <<'PY'
import os, sys, yaml
tmp = sys.argv[1]
data = {f"{k}.yml": open(f"{tmp}/{k}.yml").read()
        for k in ("totp", "webauthn", "identifiers") if os.path.exists(f"{tmp}/{k}.yml")}
yaml.safe_dump({"apiVersion": "v1", "kind": "Secret",
                "metadata": {"name": "authelia-seed", "namespace": "authelia"},
                "type": "Opaque", "stringData": data}, sys.stdout, sort_keys=False)
PY
encrypt "$tmp/authelia.yaml" state/authelia-seed.sops.yaml

if $check; then
  [ "$outdated" -eq 0 ] || echo "state/ is out of date: run make state-export, then commit state/." >&2
  exit "$outdated"
fi
if [ -n "$(git status --porcelain state)" ]; then
  echo "state/ changed: commit it (branch + PR), so a rebuild from any machine gets it."
else
  echo "state/ already up to date."
fi
