# Public entry point: a global external Application Load Balancer with a
# Google-managed certificate, in front of the Cloud Run service through a
# serverless network endpoint group. HTTP redirects to HTTPS.
#
# The certificate is issued once var.domain resolves to the load balancer's
# IP, which takes from 15 minutes to about an hour after the DNS record exists.

resource "google_compute_global_address" "lb" {
  name = "${var.name}-lb"

  depends_on = [google_project_service.apis]
}

# Points at the service by name, so it can exist before the service does.
resource "google_compute_region_network_endpoint_group" "palace" {
  name                  = "${var.name}-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = var.name
  }

  depends_on = [google_project_service.apis]
}

resource "google_compute_backend_service" "palace" {
  name                  = "${var.name}-backend"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTPS"

  custom_response_headers = [
    "Strict-Transport-Security: max-age=31536000; includeSubDomains",
  ]

  backend {
    group = google_compute_region_network_endpoint_group.palace.id
  }

  log_config {
    enable      = true
    sample_rate = 1
  }
}

resource "google_compute_url_map" "https" {
  name            = "${var.name}-https"
  default_service = google_compute_backend_service.palace.id
}

resource "google_compute_managed_ssl_certificate" "palace" {
  name = "${var.name}-cert"

  managed {
    domains = [var.domain]
  }

  lifecycle {
    create_before_destroy = true
  }
}

# TLS 1.2 and 1.3 only, modern ciphers.
resource "google_compute_ssl_policy" "modern" {
  name            = "${var.name}-tls"
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}

resource "google_compute_target_https_proxy" "palace" {
  name             = "${var.name}-https"
  url_map          = google_compute_url_map.https.id
  ssl_certificates = [google_compute_managed_ssl_certificate.palace.id]
  ssl_policy       = google_compute_ssl_policy.modern.id
}

resource "google_compute_global_forwarding_rule" "https" {
  name                  = "${var.name}-https"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "443"
  target                = google_compute_target_https_proxy.palace.id
}

# ── HTTP to HTTPS redirect ────────────────────────────────────────────────────

resource "google_compute_url_map" "redirect" {
  name = "${var.name}-redirect"

  default_url_redirect {
    https_redirect         = true
    redirect_response_code = "MOVED_PERMANENTLY_DEFAULT"
    strip_query            = false
  }
}

resource "google_compute_target_http_proxy" "redirect" {
  name    = "${var.name}-redirect"
  url_map = google_compute_url_map.redirect.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "${var.name}-http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.lb.id
  port_range            = "80"
  target                = google_compute_target_http_proxy.redirect.id
}

# ── DNS ───────────────────────────────────────────────────────────────────────

data "google_dns_managed_zone" "main" {
  count = var.manage_dns ? 1 : 0
  name  = var.dns_zone_name
}

resource "google_dns_record_set" "palace" {
  count = var.manage_dns ? 1 : 0

  managed_zone = data.google_dns_managed_zone.main[0].name
  name         = "${var.domain}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_global_address.lb.address]
}
