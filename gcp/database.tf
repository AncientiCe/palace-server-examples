# Cloud SQL for PostgreSQL with a private IP only. Every connection must use
# TLS. Palace connects as palace_app, which the setup job creates (see
# db-setup.sh); the built-in postgres user is used only by that job.

# Cloud SQL keeps a deleted instance's name reserved for up to a week, so the
# name gets a random suffix to allow destroy and apply again.
resource "random_id" "db_suffix" {
  byte_length = 2
}

resource "google_sql_database_instance" "pg" {
  name                = "${var.name}-pg-${random_id.db_suffix.hex}"
  region              = var.region
  database_version    = var.database_version
  deletion_protection = var.db_deletion_protection

  settings {
    # Enterprise Plus is the default for PostgreSQL 16+ and costs more; the
    # Enterprise edition is plenty for Palace.
    edition           = "ENTERPRISE"
    tier              = var.db_tier
    availability_type = var.db_availability_type

    disk_type       = "PD_SSD"
    disk_size       = var.db_disk_size_gb
    disk_autoresize = true

    deletion_protection_enabled = var.db_deletion_protection

    ip_configuration {
      ipv4_enabled    = false
      private_network = google_compute_network.main.id
      # Refuse unencrypted connections. Clients check the server against the
      # instance's own CA (see secrets.tf).
      ssl_mode       = "ENCRYPTED_ONLY"
      server_ca_mode = "GOOGLE_MANAGED_INTERNAL_CA"
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "02:00"
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = 7

      backup_retention_settings {
        retained_backups = var.db_backup_retention
      }
    }

    maintenance_window {
      day  = 7 # Sunday
      hour = 3
    }
  }

  depends_on = [google_service_networking_connection.psa]
}

resource "google_sql_database" "palace" {
  name     = "palace"
  instance = google_sql_database_instance.pg.name
}

# The built-in admin user. Cloud SQL creates it; this sets its password.
resource "google_sql_user" "postgres" {
  name     = "postgres"
  instance = google_sql_database_instance.pg.name
  password = random_password.db_admin.result
  # The built-in user cannot be deleted; destroy leaves it to the instance.
  deletion_policy = "ABANDON"
}
