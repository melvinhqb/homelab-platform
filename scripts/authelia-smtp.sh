#!/usr/bin/env bash
# Set the SMTP account Authelia sends its emails with (one-time codes).
# Address in platform/authelia/env.sops.yaml, password in secrets.sops.yaml,
# both encrypted with SOPS. The server is set in config/configuration.yml.
set -euo pipefail

cd "$(dirname "$0")/.."
read -rp "Sender mailbox (SMTP login), e.g. homelab@example.com: " address
read -rsp "Password of this mailbox: " password; echo

json() { jq -Rn --arg v "$1" '$v'; }
sops set platform/authelia/env.sops.yaml '["stringData"]["AUTHELIA_NOTIFIER_SMTP_USERNAME"]' "$(json "$address")"
sops set platform/authelia/env.sops.yaml '["stringData"]["AUTHELIA_NOTIFIER_SMTP_SENDER"]' "$(json "Homelab <$address>")"
sops set platform/authelia/secrets.sops.yaml '["stringData"]["smtp-password"]' "$(json "$password")"
unset password
echo "SMTP account saved. Commit it and merge: ArgoCD restarts Authelia."
