variable "account_id" {
  type = string
  validation {
    condition     = can(regex("^[a-f0-9]{32}$", var.account_id))
    error_message = "Expected a Cloudflare account ID."
  }
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id = var.account_id
  name       = "homelab"
  config_src = "cloudflare"

  lifecycle {
    prevent_destroy = true
  }
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
  config = {
    ingress = concat([
      for name, app in var.applications : {
        hostname = app.hostname
        service  = "https://traefik-tunnel.traefik.svc.cluster.local:443"
        origin_request = {
          http_host_header   = app.hostname
          origin_server_name = var.origin_server_name
          no_tls_verify      = false
          access = {
            required  = true
            team_name = var.team_name
            aud_tag   = [cloudflare_zero_trust_access_application.app[name].aud]
          }
        }
      }
    ], [{ service = "http_status:404" }])
  }
}

# Adopt the existing CLI bootstrap on the first Terraform apply or after state loss.
variable "existing_tunnel_id" {
  type    = string
  default = null
}

locals {
  bootstrap = var.existing_tunnel_id == null ? {} : { homelab = "${var.account_id}/${var.existing_tunnel_id}" }
}

import {
  for_each = local.bootstrap
  to       = cloudflare_zero_trust_tunnel_cloudflared.homelab
  id       = each.value
}

import {
  for_each = local.bootstrap
  to       = cloudflare_zero_trust_tunnel_cloudflared_config.homelab
  id       = each.value
}
