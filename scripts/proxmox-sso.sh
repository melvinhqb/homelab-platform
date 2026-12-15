#!/usr/bin/env bash
# Configure single sign-on with Authelia on the Proxmox host. Runs ON the
# Proxmox node, as root; idempotent. Launched by `make proxmox-sso`, which
# sends the OIDC client secret as the first line of stdin, then this script.
#
# - Realm `authelia` (OpenID Connect), default on the login page.
# - Users are created on first login as <user>@authelia.
# - The Authelia group `admins` becomes the Proxmox group `admins-authelia`,
#   Administrator on the whole datacenter.
set -euo pipefail

issuer=https://auth.home.melvinhqb.com
realm=authelia
group=admins-$realm

client_secret=${CLIENT_SECRET:?CLIENT_SECRET is not set}

opts=(
  --issuer-url "$issuer"
  --client-id proxmox
  --client-key "$client_secret"
  --scopes "openid profile email groups"
  --username-claim preferred_username
  --autocreate 1
  --groups-claim groups
  --groups-autocreate 1
  --groups-overwrite 1
  --default 1
  --comment "Authelia single sign-on (homelab-platform)"
)

if pveum realm list --output-format json | grep -q "\"realm\":\"$realm\""; then
  # The user name claim cannot change once the realm exists.
  modify_opts=()
  for ((i = 0; i < ${#opts[@]}; i += 2)); do
    [ "${opts[i]}" = --username-claim ] || modify_opts+=("${opts[i]}" "${opts[i+1]}")
  done
  pveum realm modify "$realm" "${modify_opts[@]}"
  echo "Realm $realm updated."
else
  pveum realm add "$realm" --type openid "${opts[@]}"
  echo "Realm $realm created."
fi

# Create the group before the first login, so its permission is in place.
pveum group list --output-format json | grep -q "\"groupid\":\"$group\"" ||
  pveum group add "$group" --comment "Authelia group admins (synced on login)"
pveum acl modify / --groups "$group" --roles Administrator
echo "Group $group is Administrator on /."
