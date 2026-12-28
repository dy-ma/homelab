mock_provider "cloudflare" {}

variables {
  account_id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}

run "closed_by_default" {
  command = plan
  assert {
    condition = (
      length(cloudflare_dns_record.app) == 0 &&
      length(cloudflare_zero_trust_access_application.app) == 0 &&
      length(cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress) == 1 &&
      cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[0].service == "http_status:404"
    )
    error_message = "A new tunnel must publish nothing."
  }
}

run "two_apps" {
  command = apply
  variables {
    team_name          = "example"
    origin_server_name = "tunnel.lab.example.org"
    otp_id             = "11111111-1111-1111-1111-111111111111"
    applications = {
      first  = { hostname = "one.example.org", zone_id = var.account_id, emails = ["one@example.org"] }
      second = { hostname = "two.example.org", zone_id = var.account_id, emails = ["two@example.org"] }
    }
  }
  assert {
    condition = alltrue([for i, name in keys(var.applications) :
      cloudflare_dns_record.app[name].proxied &&
      cloudflare_dns_record.app[name].name == var.applications[name].hostname &&
      one(cloudflare_zero_trust_access_application.app[name].allowed_idps) == var.otp_id &&
      one(cloudflare_zero_trust_access_application.app[name].policies).decision == "allow" &&
      one(one(cloudflare_zero_trust_access_application.app[name].policies).include).email.email == one(var.applications[name].emails) &&
      cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[i].hostname == var.applications[name].hostname &&
      cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[i].origin_request.access.required &&
      one(cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[i].origin_request.access.aud_tag) == cloudflare_zero_trust_access_application.app[name].aud &&
      !cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[i].origin_request.no_tls_verify
    ]) && cloudflare_zero_trust_tunnel_cloudflared_config.homelab.config.ingress[2].service == "http_status:404"
    error_message = "Each hostname needs its own allowlist and verified Access audience before the fallback."
  }
}

run "reject_wildcard" {
  command = plan
  variables {
    team_name          = "example"
    origin_server_name = "tunnel.lab.example.org"
    otp_id             = "11111111-1111-1111-1111-111111111111"
    applications = {
      unsafe = { hostname = "*.example.org", zone_id = var.account_id, emails = ["one@example.org"] }
    }
  }
  expect_failures = [var.applications]
}
