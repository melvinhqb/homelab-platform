# Homepage

[Homepage](https://gethomepage.dev) is the dashboard of the lab, at http://home.melvinhqb.com. It is reachable from the LAN only. ArgoCD deploys it from [`platform/homepage/`](../../platform/homepage/).

| File | Contents |
| --- | --- |
| `config/services.yaml` | Service tiles, with their widgets and pod states |
| `config/bookmarks.yaml` | Plain links |
| `config/widgets.yaml` | Greeting, cluster, clock, date, weather, search |
| `config/settings.yaml` | Title, theme, layout of the groups |
| `config/custom.css`, `config/custom.js` | The Mello layout and look, greeting and status sentence |
| `mello/` | Fonts and favicon, served under `/mello/` |
| `secret.sops.yaml` | `HOMEPAGE_VAR_*` values: API tokens and LAN addresses |

Every change to `config/` produces a new ConfigMap name, so ArgoCD rolls the pod out as soon as the change is merged.

## The Mello look

The page wears Mello, the personal design system: cream paper, ink, one blue accent, serif titles, hairlines instead of shadows. It is laid out like a notebook next to a journal:

- **Left, "le carnet"**: "Bonjour, Melvin." ("Bonsoir" from 18:00), a sentence that says whether every service is up ("Tout est réveillé." or "Proxmox dort."), the clock, the date, the weather, the search, the cluster meters, then the bookmarks as a table of contents.
- **Right, the services**, in numbered sections ("01 Infrastructure"), cards two by two, figures in an even grid.
- **Top right**, the log out button. It is the bookmark with `id: logout` in `bookmarks.yaml`, moved there by `custom.js` and placed first in the keyboard order; without the script it stays in the Session group.
- **On a phone**, one column: log out, the carnet, the services, the bookmarks last.

Accessibility rules the CSS and `custom.js` keep (checked with axe-core, at widths from 320 to 1920px, with the browser font at 200%, with the fonts blocked, and with every service down):

- pinch zoom allowed (Homepage blocks it: `custom.js` fixes the viewport tag);
- landmarks for screen readers: header, main (services), complementary (the carnet), navigation (bookmarks), footer; the quick launch dialog has a name;
- one tab stop per tile (the icon link, a duplicate of the name link, is taken out);
- sizes in `rem` and breakpoints in `em`: a larger browser font enlarges the text and switches the layout to one column instead of squeezing it;
- a failing top widget (cluster, weather) shows one quiet line at the bottom of the carnet;
- the status sentence names two services at most ("Proxmox, Router et 3 autres services dorment.").

Other rules: text at least 4.5:1 on the paper (`ink-subtle` only for icons and chevrons), a visible focus outline on every link and field, a service that is down shown by a ring around its dot as well as its colour, the greeting exposed as the page heading, and no animation when the system asks for reduced motion.

| File | Role |
| --- | --- |
| `settings.yaml` | Base: fixed light theme, `stone` palette, hairline cards, status dots, favicon. The bookmark groups stay out of `layout` so that they render apart and can move to the left column. |
| `widgets.yaml` | Greeting, cluster meters, clock and date (two `datetime` widgets), weather (Open-Meteo), search |
| `custom.css` | The layout and the Mello look. It repaints the `stone` palette with the Mello neutrals, so every Homepage text and hover follows. |
| `custom.js` | The greeting by the hour, the status sentence read from the status dots, the log out button |

**Weather**: no position is stored in this public repository. The browser asks for its location once per device (HTTPS only); the widget then shows the temperature and the sky. To use a fixed place instead, put `HOMEPAGE_VAR_WEATHER_LATITUDE` and `HOMEPAGE_VAR_WEATHER_LONGITUDE` in the secret and add `latitude` / `longitude` to the `openmeteo` widget.

**Fonts**: Source Serif 4 and IBM Plex Sans (Latin subset, SIL Open Font License) come from [Fontsource](https://fontsource.org) and are served by Homepage itself from `mello/`: the page makes no request to a font CDN. IBM Plex Mono ships with Homepage.

`custom.css` targets the stable hooks (`service-*`, `bookmark-*`, `information-widget-*`, ids) rather than the Tailwind classes, which change between versions. It holds no secret and no URL: Homepage serves it without login when its own auth is on. After a Homepage upgrade, preview the page (see below) and check both columns and the phone layout.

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
