#!/usr/bin/env bash
# Load the state saved by `make state-export` (state/*.sops.yaml) into a new
# cluster, before ArgoCD deploys anything. Run by `make bootstrap`.
#
# Never overwrites what the cluster already holds: on a running cluster the
# live objects are newer than state/. The Authelia seed is the exception (it
# is only read when Authelia starts on an empty database).
set -euo pipefail

cd "$(dirname "$0")/.."
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/homelab.yaml}

# <file> <what it brings back> <what happens without it>
restore() {
  local file=$1 what=$2 without=$3 ns name
  if [ ! -f "$file" ]; then
    echo "  skip     $what: no $file ($without)"
    return
  fi
  ns=$(sops -d --extract '["metadata"]["namespace"]' "$file")
  name=$(sops -d --extract '["metadata"]["name"]' "$file")
  kubectl get namespace "$ns" >/dev/null 2>&1 || kubectl create namespace "$ns" >/dev/null
  if [ "$name" = authelia-seed ]; then
    sops -d "$file" | kubectl apply -f - >/dev/null
    echo "  loaded   $what ($ns/$name)"
  elif kubectl -n "$ns" get secret "$name" >/dev/null 2>&1; then
    echo "  kept     $what: $ns/$name already exists"
  else
    sops -d "$file" | kubectl create -f - >/dev/null
    echo "  restored $what ($ns/$name)"
  fi
}

echo "Restoring the saved state (state/)"
restore state/argocd-secret.sops.yaml "ArgoCD signing key and API tokens" \
  "the Homepage ArgoCD widget needs a new token: make homepage-argocd-token"
restore state/home-wildcard-tls.sops.yaml "Let's Encrypt certificate" \
  "cert-manager requests a new one, about 2 minutes"
restore state/authelia-seed.sops.yaml "Authelia second factors" \
  "register TOTP or passkey again at the first login"
