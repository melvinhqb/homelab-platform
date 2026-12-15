# Homepage

[Homepage](https://gethomepage.dev) is the dashboard of the lab, at http://home.melvinhqb.com. It is reachable from the LAN only. ArgoCD deploys it from [`platform/homepage/`](../../platform/homepage/).

| File | Contents |
| --- | --- |
| `config/services.yaml` | Service tiles, with their widgets and pod states |
| `config/bookmarks.yaml` | Plain links |
| `config/widgets.yaml` | Top bar: cluster resources, date, search |
| `config/settings.yaml` | Title, theme, layout of the groups |
| `config/custom.css` | The Mello look: colours, type, layout |
| `mello/` | Fonts and favicon, served under `/mello/` |
| `secret.sops.yaml` | `HOMEPAGE_VAR_*` values: API tokens and LAN addresses |

Every change to `config/` produces a new ConfigMap name, so ArgoCD rolls the pod out as soon as the change is merged.

## The Mello look

The page wears Mello, the personal design system: cream paper, ink, one blue accent, serif titles, hairlines instead of shadows. Only the look comes from Mello: the content of the page (services, figures, links, groups) stays in the YAML files and does not depend on it.

- **`settings.yaml`** sets the base: fixed light theme, `stone` palette, clean header, hairline cards, refined figures, status dots, Mello favicon.
- **`custom.css`** does the rest: it repaints the `stone` palette with the Mello neutrals, so every Homepage text and hover follows, then sets the type, a 1040px column, the header (date as title, search on its right, cluster meters below), label-style group titles, grey logos, figures in an even grid, quiet widget errors and bookmarks as text links.
- **The fonts** (Source Serif 4 and IBM Plex Sans, Latin subset, SIL Open Font License) come from [Fontsource](https://fontsource.org) and are served by Homepage itself from `mello/`: the page makes no request to a font CDN.

`custom.css` targets the stable hooks (`service-*`, `bookmark-*`, `information-widget-*`) rather than the Tailwind classes, which change between versions. It holds no secret and no URL: Homepage serves it without login when its own auth is on.

After a Homepage upgrade, preview the page (see below) and check the header, the cards and the bookmarks: the CSS relies on the page structure.

## Reach the page from the LAN

Every device of the home network resolves `home.melvinhqb.com` and `*.home.melvinhqb.com` to the k3s nodes: see [LAN names](lan-dns.md). From outside the LAN, the names resolve but lead nowhere.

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

The printed token goes into `HOMEPAGE_VAR_ARGOCD_TOKEN`. `make homepage-argocd-token` does all of this and writes the token into the secret without showing it.

The token stays valid across rebuilds as long as [`state/`](../../state/) holds the ArgoCD signing key: run `make state-export` after creating it. Without it, a rebuilt ArgoCD rejects the token (the widget shows an error, and `make status` says so): run `make homepage-argocd-token` again.

### Store them

```bash
sops platform/homepage/secret.sops.yaml
```

Replace the values, save, then commit and open a PR. The Secret carries `kustomize.config.k8s.io/needs-hash`: its name changes with its content, so ArgoCD restarts Homepage with the new values.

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

Render the page from the working copy before opening a PR. The Kubernetes widgets and the dots stay empty outside the cluster, and the service widgets show an error:

```bash
docker run --rm -p 127.0.0.1:3000:3000 \
  -v "$PWD/platform/homepage/config:/app/config" \
  -v "$PWD/platform/homepage/mello:/app/public/mello:ro" \
  -e HOMEPAGE_ALLOWED_HOSTS=localhost:3000 \
  ghcr.io/gethomepage/homepage:v2.10.0
```

Then open http://localhost:3000. The `logs/` folder Homepage writes in `config/` is git-ignored.
