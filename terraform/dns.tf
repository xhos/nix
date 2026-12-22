data "cloudflare_zone" "main" {
  filter = { name = "xhos.dev" }
}

resource "cloudflare_dns_record" "edge" {
  for_each = toset(["xhos.dev", "*.xhos.dev"])
  zone_id  = data.cloudflare_zone.main.zone_id
  name     = each.key
  type     = "A"
  content  = oci_core_public_ip.edge.ip_address
  ttl      = 1 # auto
  proxied  = false
}

# straight to mizore so the page survives the edge going down
resource "cloudflare_dns_record" "status" {
  zone_id = data.cloudflare_zone.main.zone_id
  name    = "status.xhos.dev"
  type    = "A"
  content = oci_core_instance.mizore.public_ip
  ttl     = 1 # auto
  proxied = false
}
