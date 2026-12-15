# LAN names of the lab: *.home.melvinhqb.com points at the k3s nodes, where
# Traefik listens on ports 80 and 443. Every device of the home network can
# then reach Homepage, ArgoCD... with no local DNS or /etc/hosts entry.
#
# The records hold private addresses: they resolve everywhere but only lead
# somewhere from the LAN. DNS only (not proxied): Cloudflare cannot reach a
# private address. One record per node, so the names survive a node outage.
# Public names (Cloudflare Tunnel, M5) will live outside this subdomain.

data "cloudflare_zone" "lab" {
  filter = {
    name = var.dns_zone
  }
}

resource "cloudflare_dns_record" "lan_wildcard" {
  for_each = var.vms

  zone_id = data.cloudflare_zone.lab.id
  name    = "*.${var.lan_subdomain}.${var.dns_zone}"
  type    = "A"
  content = each.value.ip
  ttl     = 300
  proxied = false
  comment = "LAN ingress on ${each.key}, managed by Terraform (homelab-platform)"
}

# home.melvinhqb.com itself, not covered by the wildcard: the short address
# of Homepage, the lab's start page.
resource "cloudflare_dns_record" "lan_root" {
  for_each = var.vms

  zone_id = data.cloudflare_zone.lab.id
  name    = "${var.lan_subdomain}.${var.dns_zone}"
  type    = "A"
  content = each.value.ip
  ttl     = 300
  proxied = false
  comment = "LAN ingress on ${each.key}, managed by Terraform (homelab-platform)"
}

# The Proxmox host itself: more specific than the wildcard, so
# pve.home.melvinhqb.com leads to Proxmox (port 8006), not to the k3s nodes.
# Single sign-on with Authelia needs this name: Proxmox sends the address it
# was opened with as OIDC redirect URI.
resource "cloudflare_dns_record" "proxmox" {
  zone_id = data.cloudflare_zone.lab.id
  name    = "pve.${var.lan_subdomain}.${var.dns_zone}"
  type    = "A"
  content = var.proxmox_host_ip
  ttl     = 300
  proxied = false
  comment = "Proxmox host, managed by Terraform (homelab-platform)"
}
