# Every secret Palace needs lives in Secret Manager. Cloud Run reads them when
# an instance starts; they never appear in the service definition. Terraform
# state also holds them, so keep state in an encrypted backend.

resource "random_password" "db_admin" {
  length  = 32
  special = false
}

resource "random_password" "app_db" {
  length  = 32
  special = false
}

resource "random_id" "jwt_secret" {
  byte_length = 32
}

resource "random_id" "bootstrap_token" {
  byte_length = 24
}

locals {
  # The instance's server CA certificate is mounted as a file at this path in
  # the Palace container and the setup job.
  db_ca_dir  = "/cloudsql"
  db_ca_file = "${local.db_ca_dir}/server-ca.pem"

  # verify-ca, not verify-full: the server certificate of a Cloud SQL instance
  # with the per-instance CA does not name its private IP, so a hostname check
  # against the IP always fails. verify-ca still proves the server holds a
  # certificate signed by this instance's own CA.
  app_db_url = format(
    "postgres://palace_app:%s@%s:5432/%s?sslmode=verify-ca&sslrootcert=%s",
    random_password.app_db.result,
    google_sql_database_instance.pg.private_ip_address,
    google_sql_database.palace.name,
    local.db_ca_file,
  )

  # Names are listed separately so for_each does not depend on secret values.
  secret_names = [
    "license-key", "jwt-secret", "bootstrap-token", "db-admin-password",
    "db-app-password", "database-url", "db-server-ca", "proxy-nginx-config",
  ]

  secrets = {
    license-key        = var.license_key
    jwt-secret         = random_id.jwt_secret.hex
    bootstrap-token    = random_id.bootstrap_token.hex
    db-admin-password  = random_password.db_admin.result
    db-app-password    = random_password.app_db.result
    database-url       = local.app_db_url
    db-server-ca       = google_sql_database_instance.pg.server_ca_cert[0].cert
    proxy-nginx-config = file("${path.module}/proxy/default.conf.template")
  }
}

resource "google_secret_manager_secret" "s" {
  for_each = toset(local.secret_names)

  secret_id = "${var.name}-${each.key}"

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "s" {
  for_each = google_secret_manager_secret.s

  secret      = each.value.id
  secret_data = local.secrets[each.key]
}

# ── Who may read what ─────────────────────────────────────────────────────────
# Two service accounts with no project roles at all, only access to their own
# secrets.

resource "google_service_account" "palace" {
  account_id   = "${var.name}-run"
  display_name = "Palace Server (Cloud Run)"

  depends_on = [google_project_service.apis]
}

resource "google_service_account" "db_setup" {
  account_id   = "${var.name}-db-setup"
  display_name = "Palace database setup job"

  depends_on = [google_project_service.apis]
}

locals {
  secret_readers = {
    palace = {
      member  = google_service_account.palace.member
      secrets = ["license-key", "jwt-secret", "bootstrap-token", "database-url", "db-server-ca", "proxy-nginx-config"]
    }
    db_setup = {
      member  = google_service_account.db_setup.member
      secrets = ["db-admin-password", "db-app-password", "db-server-ca"]
    }
  }

  secret_grants = merge([
    for reader, r in local.secret_readers : {
      for s in r.secrets : "${reader}/${s}" => { member = r.member, secret = s }
    }
  ]...)
}

resource "google_secret_manager_secret_iam_member" "readers" {
  for_each = local.secret_grants

  secret_id = google_secret_manager_secret.s[each.value.secret].id
  role      = "roles/secretmanager.secretAccessor"
  member    = each.value.member
}
