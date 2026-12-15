# LAN names

The web interfaces of the lab are reached by name, from any device of the home network, under `home.melvinhqb.com`:

| Name | Serves | Defined in |
| --- | --- | --- |
| `home.melvinhqb.com` | Homepage (HTTP) | `platform/homepage/ingress.yaml` |
| `argocd.home.melvinhqb.com` | ArgoCD UI (HTTPS) | `platform/argocd/ingressroute.yaml` |
| `traefik.home.melvinhqb.com` | Traefik dashboard (HTTP, read-only) | `platform/traefik-dashboard/` |

## How it works

[`terraform/dns.tf`](../../terraform/dns.tf) creates, for each k3s node, a Cloudflare record `*.home.melvinhqb.com` → the node's LAN address, plus one for `home.melvinhqb.com` itself (the wildcard does not cover it), the short address of Homepage. Traefik, exposed by ServiceLB on every node, then routes each name to its service. A new service only needs an Ingress or IngressRoute with its `<name>.home.melvinhqb.com` host: the wildcard already covers it.

- The records are **DNS only** (not proxied): Cloudflare cannot reach a private address.
- They resolve from anywhere, but a private address only leads somewhere from the LAN. Nothing is exposed to the Internet.
- One record per node: if a node is down, clients fall back to the other one.
- Public names (Cloudflare Tunnel, M5) will live outside `home.`, so the two never mix.

## Apply a change

The Cloudflare API token goes in `terraform/.env`, next to the Proxmox credentials (see [`.env.example`](../../terraform/.env.example)). It only needs the permission **Zone > DNS > Edit** on the `melvinhqb.com` zone. Then:

```bash
make tf-apply
```

`make destroy` also removes the records, and `make rebuild` creates them again.

## Check resolution

```bash
dig +short argocd.home.melvinhqb.com               # resolver of the workstation
dig +short argocd.home.melvinhqb.com @<router IP>  # the router, used by every device
```

Both must list the node addresses. Some routers drop DNS answers that point to private addresses (DNS rebinding protection): the second command then returns nothing.
