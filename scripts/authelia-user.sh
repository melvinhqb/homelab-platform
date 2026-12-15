#!/usr/bin/env bash
# Set the email and/or password of an Authelia user in platform/authelia/users.sops.yaml.
# The password is typed twice (hidden), hashed with argon2id by the pinned
# Authelia image, and only its digest is stored, encrypted with SOPS.
#
# Usage: scripts/authelia-user.sh <user> [--email] [--password]
#        (no option: both)
set -euo pipefail

cd "$(dirname "$0")/.."
file=platform/authelia/users.sops.yaml
user=${1:?usage: $0 <user> [--email] [--password]}
shift
want_email=false want_password=false
[ $# -eq 0 ] && want_email=true && want_password=true
for arg in "$@"; do
  case "$arg" in
    --email) want_email=true ;;
    --password) want_password=true ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

# Same image as the deployment (tag and digest from the kustomization).
image="ghcr.io/authelia/authelia:$(sed -n 's/^ *newTag: //p' platform/authelia/kustomization.yaml)"

email="" digest=""
if $want_email; then
  read -rp "Email of $user: " email
fi
if $want_password; then
  read -rsp "New password of $user: " p1; echo
  read -rsp "Again: " p2; echo
  [ "$p1" = "$p2" ] || { echo "Passwords differ." >&2; exit 1; }
  [ ${#p1} -ge 12 ] || { echo "Use at least 12 characters." >&2; exit 1; }
  # The password goes through an environment variable, not the docker
  # command line (visible in the workstation's process list).
  digest=$(AUTHELIA_NEW_PASSWORD="$p1" docker run --rm -e AUTHELIA_NEW_PASSWORD --entrypoint sh "$image" \
    -c 'authelia crypto hash generate argon2 --password "$AUTHELIA_NEW_PASSWORD"' 2>/dev/null |
    sed -n 's/^Digest: //p')
  unset p1 p2
  [ -n "$digest" ] || { echo "Hashing failed." >&2; exit 1; }
fi

# Rewrite the users_database.yml value, then store it back encrypted.
new=$(sops -d --extract '["stringData"]["users_database.yml"]' "$file" |
  USER_NAME="$user" EMAIL="$email" DIGEST="$digest" python3 -c '
import os, sys, yaml, json
db = yaml.safe_load(sys.stdin)
u = db["users"].setdefault(os.environ["USER_NAME"], {"displayname": os.environ["USER_NAME"], "groups": []})
if os.environ["EMAIL"]: u["email"] = os.environ["EMAIL"]
if os.environ["DIGEST"]: u["password"] = os.environ["DIGEST"]
print(json.dumps(yaml.safe_dump(db, sort_keys=False)))
')
sops set "$file" '["stringData"]["users_database.yml"]' "$new"
echo "Updated $user in $file. Commit it and merge: ArgoCD restarts Authelia."
