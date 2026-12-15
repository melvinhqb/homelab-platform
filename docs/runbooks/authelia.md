# Authelia

[Authelia](https://www.authelia.com) is the login portal of the lab, at https://auth.home.melvinhqb.com. It asks for a password and a second factor (TOTP code or passkey), then lets the user through to the LAN services. ArgoCD deploys it from [`platform/authelia/`](../../platform/authelia/).

| Service | How it is protected |
| --- | --- |
| Homepage, Traefik dashboard | Traefik asks Authelia about every request (forward-auth middleware) |
| ArgoCD | ArgoCD logs in with Authelia (OpenID Connect): **Log in via Authelia** button |
| Proxmox | Proxmox logs in with Authelia (OpenID Connect): realm **authelia** on its login page, at https://pve.home.melvinhqb.com |

Only members of the `admins` group get in, with two factors. Everything else under `home.melvinhqb.com` is denied.

## One login, one logout

- **Log in once.** The Authelia session cookie is set on `home.melvinhqb.com` and all its subdomains: after one login, every service behind Authelia opens directly. The ArgoCD tile of Homepage starts the Authelia login itself (`/auth/login`), and the consent to share the identity with ArgoCD is asked once, then remembered for a year: ArgoCD opens already logged in.
- **Log out once.**
  - *From ArgoCD* (Log out): ArgoCD ends its session, then sends the browser to Authelia's logout (`logoutURL`): everything is logged out.
  - *From Homepage* (Session > Log out) or the Authelia portal: the Authelia session ends, so Homepage, Traefik and the other services ask for a login again. ArgoCD holds its own token, which stays valid until it expires (1 hour at most): Authelia has no back-channel logout to tell ArgoCD.

## Proxmox

Proxmox is not in Kubernetes: its side of the single sign-on is set on the host by [`scripts/proxmox-sso.sh`](../../scripts/proxmox-sso.sh), run from the workstation with:

```bash
make proxmox-sso
```

It sends the client secret ([`platform/authelia/proxmox-client.sops.yaml`](../../platform/authelia/proxmox-client.sops.yaml)) over SSH and creates or updates:

- the realm `authelia`, default on the login page. Users are created on first login as `<user>@authelia`;
- the group `admins-authelia`, Administrator on `/`. Proxmox fills it from the Authelia `groups` claim at each login.

Open Proxmox at **https://pve.home.melvinhqb.com** (through Traefik, see [`platform/proxmox/`](../../platform/proxmox/)): Proxmox sends the address it was opened with to Authelia, which only accepts this one. If the cluster is down, Traefik and Authelia are too: open the host directly at **https://pve-host.home.melvinhqb.com:8006** (or its IP address) and use a local account (`root@pam`, `melvin@pve`).

The Terraform token cannot do this: managing realms and permissions needs `Permissions.Modify`, which would let it grant itself any right.

## Files

| File | Contents |
| --- | --- |
| `config/configuration.yml` | Settings, access rules, OIDC client of ArgoCD. No secret |
| `users.sops.yaml` | Users: argon2id password digest, email, groups |
| `secrets.sops.yaml` | Random keys (session, storage, OIDC), SMTP password |
| `env.sops.yaml` | SMTP login and sender address |
| `argocd-oidc.sops.yaml` | ArgoCD's client secret, in the `argocd` namespace |
| `proxmox-client.sops.yaml` | Proxmox's client secret, sent to the host by `make proxmox-sso` (not deployed) |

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
5. Save the second factor for the next rebuild: `make state-export`, then commit `state/`. A rebuild restores it, so you do not register it again (see [`state/`](../../state/)).

For ArgoCD, click **Log in via Authelia**. The local `admin` account still works: it is the break-glass access if Authelia is down.

## Troubleshooting

```bash
kubectl -n authelia logs deploy/authelia
```

- **ArgoCD logs in, then shows its login page again**, with `x509: certificate signed by unknown authority` in the `argocd-server` logs: argocd-server builds its OIDC client once, at startup, from the settings of that moment. After any change to `oidc.config`, restart it (deleting the pod leaves no drift for ArgoCD to undo):

  ```bash
  kubectl -n argocd delete pod -l app.kubernetes.io/name=argocd-server
  ```

- **Homepage answers 404 or 500**: Traefik cannot reach the middleware or Authelia. Check that the `authelia` pod is ready.
- **Banned after failed attempts**: 5 failures in 2 minutes ban the account for 10 minutes.
- **Second factor lost**: delete the user's TOTP registration, then register again:

  ```bash
  kubectl -n authelia exec deploy/authelia -- authelia storage user totp delete melvin
  ```

  Once registered again, run `make state-export` and commit `state/`: otherwise the next rebuild restores the old one.
