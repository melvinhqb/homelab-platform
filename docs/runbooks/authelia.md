# Authelia

[Authelia](https://www.authelia.com) is the login portal of the lab, at https://auth.home.melvinhqb.com. It asks for a password and a second factor (TOTP code or passkey), then lets the user through to the LAN services. ArgoCD deploys it from [`platform/authelia/`](../../platform/authelia/).

| Service | How it is protected |
| --- | --- |
| Homepage, Traefik dashboard | Traefik asks Authelia about every request (forward-auth middleware) |
| ArgoCD | ArgoCD logs in with Authelia (OpenID Connect): **Log in via Authelia** button |
| Proxmox | Its own login (not behind Traefik) |

Only members of the `admins` group get in, with two factors. Everything else under `home.melvinhqb.com` is denied.

## Files

| File | Contents |
| --- | --- |
| `config/configuration.yml` | Settings, access rules, OIDC client of ArgoCD. No secret |
| `users.sops.yaml` | Users: argon2id password digest, email, groups |
| `secrets.sops.yaml` | Random keys (session, storage, OIDC), SMTP password |
| `env.sops.yaml` | SMTP login and sender address |
| `argocd-oidc.sops.yaml` | ArgoCD's client secret, in the `argocd` namespace |

The three Authelia Secrets carry `kustomize.config.k8s.io/needs-hash`: their name changes with their content, so ArgoCD restarts Authelia after any change. Authelia's own data (second-factor registrations) lives in SQLite on the `authelia-data` volume.

## Set a password or an email

```bash
scripts/authelia-user.sh melvin              # email and password
scripts/authelia-user.sh melvin --password   # password only
```

The password is typed twice, hashed with argon2id by the pinned Authelia image, and only the digest is stored, encrypted. Commit, open a PR, merge.

## Set the SMTP account

Authelia sends one-time codes by email (second-factor registration). It uses an Infomaniak mailbox of the domain, which the domain's SPF record already allows:

```bash
scripts/authelia-smtp.sh
```

Authelia checks the SMTP login at startup: with a wrong password, the pod does not start and its logs say why.

## First login

1. Open https://home.melvinhqb.com: you land on the Authelia portal.
2. Log in with the user name and password.
3. Register a second factor: Authelia emails a one-time code to confirm it is you, then shows a QR code for an authenticator app (Aegis, Google Authenticator, Bitwarden…), or registers a passkey.
4. You are sent back to Homepage. Tick **Remember me** to stay logged in for a week on this device.

For ArgoCD, click **Log in via Authelia**. The local `admin` account still works: it is the break-glass access if Authelia is down.

## Troubleshooting

```bash
kubectl -n authelia logs deploy/authelia
```

- **Homepage answers 404 or 500**: Traefik cannot reach the middleware or Authelia. Check that the `authelia` pod is ready.
- **Banned after failed attempts**: 5 failures in 2 minutes ban the account for 10 minutes.
- **Second factor lost**: delete the user's TOTP registration, then register again:

  ```bash
  kubectl -n authelia exec deploy/authelia -- authelia storage user totp delete melvin
  ```
