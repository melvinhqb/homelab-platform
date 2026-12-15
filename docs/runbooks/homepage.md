# Homepage

[Homepage](https://gethomepage.dev) is the dashboard of the lab, at http://homepage.melvinhqb.com. It is reachable from the LAN only. ArgoCD deploys it from [`platform/homepage/`](../../platform/homepage/).

| File | Contents |
| --- | --- |
| `config/services.yaml` | Service tiles, with their widgets and pod states |
| `config/bookmarks.yaml` | Plain links |
| `config/widgets.yaml` | Top bar: cluster resources, date, search |
| `config/settings.yaml` | Title, theme, layout of the groups |
| `secret.sops.yaml` | `HOMEPAGE_VAR_*` values: API tokens and LAN addresses |

Every change to `config/` produces a new ConfigMap name, so ArgoCD rolls the pod out as soon as the change is merged.

## Reach the page from the LAN

The LAN names below do not resolve on the Internet. Point them at a node's LAN address, where Traefik listens on ports 80 and 443:

| Name | Serves | Defined in |
| --- | --- | --- |
| `homepage.melvinhqb.com` | Homepage (HTTP) | `platform/homepage/ingress.yaml` |
| `argocd.melvinhqb.com` | ArgoCD UI (HTTPS, self-signed certificate) | `platform/argocd/ingressroute.yaml` |
| `traefik.melvinhqb.com` | Traefik dashboard (HTTP, read-only) | `platform/traefik-dashboard/` |

- **One workstation:** add this line to `/etc/hosts`:

  ```
  <node IP>  homepage.melvinhqb.com argocd.melvinhqb.com traefik.melvinhqb.com
  ```

- **Whole LAN:** add the same records to the local DNS (router or Pi-hole), if it supports local records.

The browser warns about the ArgoCD certificate: it is Traefik's default self-signed one. Accept it once. Trusted certificates come with cert-manager (see the extensions in the README).

Any node works, because ServiceLB exposes Traefik on all of them.

## Create the API tokens

The widgets need two read-only tokens. Store them in the secret, never in `config/`.

### Proxmox

On the Proxmox host, as root:

```bash
pveum user add homepage@pve --comment "Homepage dashboard (read-only)"
pveum acl modify / --users homepage@pve --roles PVEAuditor
pveum user token add homepage@pve homepage --privsep 0
```

The last command prints the token secret (`value`) only once. It goes into `HOMEPAGE_VAR_PROXMOX_TOKEN_SECRET`.

### ArgoCD

The `homepage` account is declared in [`platform/argocd/patches/`](../../platform/argocd/patches/). It is limited to API tokens and can only read Applications. To create its token from the workstation:

```bash
export KUBECONFIG=~/.kube/homelab.yaml
kubectl -n argocd port-forward svc/argocd-server 8080:443 >/dev/null &
PASS=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
SESSION=$(curl -sk https://localhost:8080/api/v1/session \
  -d "{\"username\":\"admin\",\"password\":\"$PASS\"}" | jq -r .token)
curl -sk -X POST -H "Authorization: Bearer $SESSION" \
  https://localhost:8080/api/v1/account/homepage/token -d '{"name":"homepage"}' | jq -r .token
kill %1
```

The printed token goes into `HOMEPAGE_VAR_ARGOCD_TOKEN`. `make rebuild` creates a new ArgoCD instance, so run this again after a rebuild.

### Store them

```bash
sops platform/homepage/secret.sops.yaml
```

Replace the `replace-me` values, save, then commit and open a PR. Homepage reads environment variables only at startup: once ArgoCD has synced the new secret, restart the pod:

```bash
kubectl -n homepage rollout restart deploy/homepage
```

## Add a service

- **Hand-written tile:** add an entry to `config/services.yaml`. Icons come from [dashboard-icons](https://dashboardicons.com) (`grafana.svg`) or [Material Design Icons](https://pictogrammers.com/library/mdi/) (`mdi-chart-line`). Give `namespace` and `app` to show the pod state (label `app.kubernetes.io/name`).
- **Automatic tile:** for a service with an Ingress, add annotations to the Ingress. Homepage then lists it with no change in `config/`:

  ```yaml
  metadata:
    annotations:
      gethomepage.dev/enabled: "true"
      gethomepage.dev/group: Apps
      gethomepage.dev/name: Grafana
      gethomepage.dev/icon: grafana.svg
      gethomepage.dev/description: Dashboards
  ```

## Preview a change locally

Render the page from the working copy before opening a PR. The Kubernetes widgets stay empty outside the cluster:

```bash
docker run --rm -p 127.0.0.1:3000:3000 \
  -v "$PWD/platform/homepage/config:/app/config" \
  -e HOMEPAGE_ALLOWED_HOSTS=localhost:3000 \
  ghcr.io/gethomepage/homepage:v2.10.0
```

Then open http://localhost:3000. The `logs/` folder Homepage writes in `config/` is git-ignored.
