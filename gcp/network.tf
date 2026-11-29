# The APIs this recipe uses, a VPC with one subnet, and Private Service Access
# so Cloud SQL gets a private IP in that VPC. Cloud Run reaches the database
# through Direct VPC egress (see cloudrun.tf); there is no NAT gateway.

locals {
  apis = concat(
    [
      "compute.googleapis.com",
      "iam.googleapis.com",
      "run.googleapis.com",
      "sqladmin.googleapis.com",
      "servicenetworking.googleapis.com",
      "secretmanager.googleapis.com",
    ],
    var.manage_dns ? ["dns.googleapis.com"] : [],
  )
}

resource "google_project_service" "apis" {
  for_each = toset(local.apis)

  service = each.value
  # Leave the APIs on after destroy: other things in the project may use them.
  disable_on_destroy = false
}

resource "google_compute_network" "main" {
  name                    = "${var.name}-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "main" {
  name                     = "${var.name}-${var.region}"
  network                  = google_compute_network.main.id
  region                   = var.region
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

# ── Private Service Access for Cloud SQL ──────────────────────────────────────

resource "google_compute_global_address" "psa" {
  name          = "${var.name}-psa"
  network       = google_compute_network.main.id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = var.psa_address
  prefix_length = var.psa_prefix_length
}

resource "google_service_networking_connection" "psa" {
  network                 = google_compute_network.main.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.psa.name]
  # Deleting the peering often fails while Google still holds the range for a
  # deleted Cloud SQL instance; destroy simply forgets it instead.
  deletion_policy = "ABANDON"
}
