data "cloudflare_zone" "main" {
  filter = { name = "xhos.dev" }
}

resource "cloudflare_dns_record" "edge" {
  for_each = toset(["xhos.dev", "*.xhos.dev", "mail.nagomi.xhos.dev"])
  zone_id  = data.cloudflare_zone.main.zone_id
  name     = each.key
  type     = "A"
  content  = oci_core_public_ip.edge.ip_address
  ttl      = 1
  proxied  = false
}

# made by hand before the edge moved, drop once applied
import {
  to = cloudflare_dns_record.edge["mail.nagomi.xhos.dev"]
  id = "${data.cloudflare_zone.main.zone_id}/36538b7d6e62470f31c2726cec4fdb6a"
}

resource "cloudflare_dns_record" "status" {
  zone_id = data.cloudflare_zone.main.zone_id
  name    = "status.xhos.dev"
  type    = "A"
  content = oci_core_instance.mizore.public_ip
  ttl     = 1
  proxied = false
}
