# Rebuild state

What `make destroy && make rebuild` would otherwise lose: it lives in the
cluster, not in Git. Each file is a Kubernetes Secret, encrypted with SOPS
like the ones under `platform/`.

| File | Holds | Without it, after a rebuild |
| --- | --- | --- |
| `argocd-secret.sops.yaml` | ArgoCD signing key and API token lists | The Homepage ArgoCD widget fails (401): `make homepage-argocd-token` |
| `home-wildcard-tls.sops.yaml` | Let's Encrypt certificate for `home.melvinhqb.com` and `*.home.melvinhqb.com` | cert-manager requests a new one (about 2 minutes; Let's Encrypt allows 5 identical certificates a week) |
| `authelia-seed.sops.yaml` | Second factors (TOTP, passkeys) and OIDC identifiers of the Authelia users | Register a TOTP app or a passkey again at the first login |

## Save

```bash
make state-export
```

Then commit `state/` (branch + PR). Run it again after a change worth
keeping: a second factor registered or reset, an ArgoCD token created, a
certificate renewed (every 60 days; an older one still restores, and
cert-manager renews it). `make status` and `make destroy` say when `state/`
is out of date; `make destroy` stops until it is saved (`FORCE=1` goes on
anyway).

## Restore

`make bootstrap` (run by `make rebuild`) loads these Secrets before ArgoCD
deploys anything ([`scripts/state-restore.sh`](../scripts/state-restore.sh)):

- `argocd-secret` and the certificate are created only if absent: a running
  cluster always keeps its own, newer, objects. cert-manager adopts the
  restored certificate without asking Let's Encrypt.
- `authelia-seed` is read by an init container of Authelia
  ([`platform/authelia/deployment.yaml`](../platform/authelia/deployment.yaml)),
  only when its database is empty.

## Not here, on purpose

- Passwords and API keys set by hand (`platform/*/…sops.yaml`): already in Git.
- The Proxmox side (realm `authelia`, `homepage@pve` token): on the Proxmox
  host, which a rebuild does not touch. After a reinstall of the host:
  `make proxmox-sso` and the token in
  [`docs/runbooks/homepage.md`](../docs/runbooks/homepage.md).
- The Authelia sessions and consents: logging in again is enough.
