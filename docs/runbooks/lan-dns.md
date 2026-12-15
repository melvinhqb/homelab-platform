# LAN names

The web interfaces of the lab are reached by name, from any device of the home network, under `home.melvinhqb.com`:

| Name | Serves | Login | Defined in |
| --- | --- | --- | --- |
| `home.melvinhqb.com` | Homepage | Authelia | `platform/homepage/ingress.yaml` |
| `auth.home.melvinhqb.com` | Authelia login portal | — | `platform/authelia/ingress.yaml` |
| `argocd.home.melvinhqb.com` | ArgoCD UI | Authelia (OIDC) or local admin | `platform/argocd/ingressroute.yaml` |
| `traefik.home.melvinhqb.com` | Traefik dashboard (read-only) | Authelia | `platform/traefik/` |
| `pve.home.melvinhqb.com` | Proxmox, through Traefik | Authelia (OIDC) or local accounts | `platform/proxmox/` |
| `pve-host.home.melvinhqb.com:8006` | Proxmox host directly, break-glass when the cluster is down (self-signed certificate) | Local accounts | `terraform/dns.tf` |

See [Authelia](authelia.md) for the login.

All of them are served in HTTPS with a trusted Let's Encrypt certificate; `http://` is redirected to `https://` (see [TLS](#tls)).

## How it works

[`terraform/dns.tf`](../../terraform/dns.tf) creates, for each k3s node, a Cloudflare record `*.home.melvinhqb.com` → the node's LAN address, plus one for `home.melvinhqb.com` itself (the wildcard does not cover it), the short address of Homepage, and one for `pve-host.home.melvinhqb.com`, which points at the Proxmox host instead of the nodes. Traefik forwards `pve.home.melvinhqb.com` to it, checking the host's certificate against the Proxmox cluster CA. Traefik, exposed by ServiceLB on every node, then routes each name to its service. A new service only needs an Ingress or IngressRoute with its `<name>.home.melvinhqb.com` host: the wildcard already covers it.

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

## TLS

[cert-manager](https://cert-manager.io) gets one Let's Encrypt certificate for `home.melvinhqb.com` and `*.home.melvinhqb.com` ([`platform/tls/`](../../platform/tls/)), and renews it 30 days before it expires. Traefik serves it by default on every HTTPS route, so a new service needs no TLS configuration.

- Let's Encrypt checks domain ownership with a **DNS-01 challenge**: cert-manager publishes a temporary TXT record through the Cloudflare API. The lab never has to be reachable from the Internet.
- cert-manager has its own Cloudflare token (Zone > DNS > Edit on `melvinhqb.com`), in [`platform/tls/cloudflare-api-token.sops.yaml`](../../platform/tls/cloudflare-api-token.sops.yaml). It is not the Terraform token of the workstation: each can be revoked alone.
- To test a change without hitting the production rate limits, point the Certificate at the `letsencrypt-staging` issuer first.

Check the certificate:

```bash
kubectl -n kube-system get certificate home-wildcard        # READY must be True
kubectl -n kube-system describe certificate home-wildcard   # events, renewal time
```

If it stays not ready, follow the chain: `kubectl get certificaterequest,order,challenge -A`, then the logs of `deploy/cert-manager` in the `cert-manager` namespace.
