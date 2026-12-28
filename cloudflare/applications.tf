variable "team_name" {
  description = "Zero Trust team slug (without .cloudflareaccess.com)."
  type        = string
  default     = ""
}

variable "origin_server_name" {
  description = "TLS name covered by the private Traefik wildcard."
  type        = string
  default     = ""
}

variable "otp_id" {
  description = "ID of the existing One-time PIN identity provider."
  type        = string
  default     = ""
}

variable "applications" {
  description = "Only include applications approved for publication. Each gets an independent Access policy."
  type = map(object({
    hostname = string
    zone_id  = string
    emails   = set(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for app in values(var.applications) :
      can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?){2,}$", app.hostname)) &&
      can(regex("^[a-f0-9]{32}$", app.zone_id)) &&
      length(app.emails) > 0 && alltrue([for email in app.emails : can(regex("^[^@*[:space:]]+@[^@*[:space:]]+\\.[^@*[:space:]]+$", email))])
    ]) && length(distinct([for app in values(var.applications) : app.hostname])) == length(var.applications)
    error_message = "Use unique exact subdomains, zone IDs, and nonempty lists of individual emails."
  }

  validation {
    condition = length(var.applications) == 0 || (
      can(regex("^[a-z0-9-]+$", var.team_name)) &&
      can(regex("^[a-z0-9-]+(\\.[a-z0-9-]+){2,}$", var.origin_server_name)) &&
      length(trimspace(var.otp_id)) > 0
    )
    error_message = "Publishing requires the team slug, origin certificate name and One-time PIN provider ID."
  }
}

resource "cloudflare_zero_trust_access_application" "app" {
  for_each         = var.applications
  account_id       = var.account_id
  name             = each.key
  type             = "self_hosted"
  domain           = each.value.hostname
  destinations     = [{ type = "public", uri = each.value.hostname }]
  allowed_idps     = [var.otp_id]
  session_duration = "12h"
  policies = [{
    name       = "Approved users"
    decision   = "allow"
    precedence = 1
    include    = [for address in each.value.emails : { email = { email = address } }]
  }]
}

resource "cloudflare_dns_record" "app" {
  for_each   = var.applications
  zone_id    = each.value.zone_id
  name       = each.value.hostname
  type       = "CNAME"
  content    = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  proxied    = true
  ttl        = 1
  depends_on = [cloudflare_zero_trust_tunnel_cloudflared_config.homelab]
}
