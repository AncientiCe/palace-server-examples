# Cloud Run: the Palace Server service and the one-off database setup job.
#
# Each service instance runs two containers. An nginx proxy is the ingress
# container: it receives every request, answers /metrics with 404, lets
# /bootstrap through only with the bootstrap token, and forwards the rest to
# Palace on localhost:8080. Palace itself is never the ingress.
#
# Palace runs an embedding worker in the background, so instances keep their
# CPU between requests (instance-based billing) and never scale to zero.
#
# Secrets are referenced by the exact version Terraform wrote, so changing a
# secret through Terraform rolls out a new revision.

locals {
  palace_image = "ghcr.io/ancientice/palace-server:${var.palace_version}"

  palace_env = merge(
    {
      PALACE_PUBLIC_URL         = "https://${var.domain}"
      PALACE_DB_MAX_CONNECTIONS = "10"
    },
    var.monthly_license ? {
      PALACE_LICENSE_API_URL = "https://api.palacememory.com/api/licenses/validate"
    } : {},
  )

  palace_secret_env = merge(
    {
      DATABASE_URL       = "database-url"
      PALACE_LICENSE_KEY = "license-key"
      PALACE_JWT_SECRET  = "jwt-secret"
    },
    var.enable_bootstrap ? { PALACE_BOOTSTRAP_TOKEN = "bootstrap-token" } : {},
  )

  vpc_access = {
    network    = google_compute_network.main.id
    subnetwork = google_compute_subnetwork.main.id
  }
}

# ── Palace Server ─────────────────────────────────────────────────────────────

resource "google_cloud_run_v2_service" "palace" {
  count = var.deploy_service ? 1 : 0

  name     = var.name
  location = var.region
  # Only the load balancer (and the VPC) can reach the service; its run.app
  # URL answers 404 from the internet.
  ingress = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  # Palace authenticates its own users, so Cloud Run does not check IAM.
  invoker_iam_disabled = true
  deletion_protection  = false

  template {
    service_account       = google_service_account.palace.email
    execution_environment = "EXECUTION_ENVIRONMENT_GEN2"
    timeout               = var.request_timeout

    scaling {
      min_instance_count = max(var.min_instances, 1)
      max_instance_count = max(var.max_instances, var.min_instances)
    }

    # Direct VPC egress, private ranges only: traffic to Cloud SQL's private IP
    # goes through the VPC; the license check goes straight to the internet.
    vpc_access {
      egress = "PRIVATE_RANGES_ONLY"
      network_interfaces {
        network    = local.vpc_access.network
        subnetwork = local.vpc_access.subnetwork
      }
    }

    # ── Ingress proxy ──
    containers {
      name       = "proxy"
      image      = var.proxy_image
      depends_on = ["palace"]

      ports {
        container_port = 8081
      }

      resources {
        limits = {
          cpu    = var.proxy_cpu
          memory = var.proxy_memory
        }
        cpu_idle          = false
        startup_cpu_boost = true
      }

      env {
        name  = "NGINX_ENVSUBST_FILTER"
        value = "^PALACE_"
      }

      # The proxy compares X-Bootstrap-Token with this. Empty means /bootstrap
      # is always 404.
      dynamic "env" {
        for_each = var.enable_bootstrap ? [1] : []
        content {
          name = "PALACE_BOOTSTRAP_TOKEN"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.s["bootstrap-token"].secret_id
              version = google_secret_manager_secret_version.s["bootstrap-token"].version
            }
          }
        }
      }

      dynamic "env" {
        for_each = var.enable_bootstrap ? [] : [1]
        content {
          name  = "PALACE_BOOTSTRAP_TOKEN"
          value = ""
        }
      }

      volume_mounts {
        name       = "proxy-config"
        mount_path = "/etc/nginx/templates"
      }

      startup_probe {
        tcp_socket {
          port = 8081
        }
        period_seconds    = 2
        failure_threshold = 15
      }
    }

    # ── Palace Server ──
    containers {
      name  = "palace"
      image = local.palace_image

      resources {
        limits = {
          cpu    = var.palace_cpu
          memory = var.palace_memory
        }
        cpu_idle          = false
        startup_cpu_boost = true
      }

      dynamic "env" {
        for_each = local.palace_env
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.palace_secret_env
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.s[env.value].secret_id
              version = google_secret_manager_secret_version.s[env.value].version
            }
          }
        }
      }

      volume_mounts {
        name       = "db-ca"
        mount_path = local.db_ca_dir
      }

      # Ready once the database is reachable and migrations have run.
      startup_probe {
        http_get {
          path = "/readyz"
          port = 8080
        }
        period_seconds    = 5
        timeout_seconds   = 3
        failure_threshold = 48
      }

      liveness_probe {
        http_get {
          path = "/healthz"
          port = 8080
        }
        period_seconds    = 15
        timeout_seconds   = 5
        failure_threshold = 3
      }
    }

    volumes {
      name = "proxy-config"
      secret {
        secret = google_secret_manager_secret.s["proxy-nginx-config"].secret_id
        items {
          version = google_secret_manager_secret_version.s["proxy-nginx-config"].version
          path    = "default.conf.template"
          mode    = 292 # 0444
        }
      }
    }

    volumes {
      name = "db-ca"
      secret {
        secret = google_secret_manager_secret.s["db-server-ca"].secret_id
        items {
          version = google_secret_manager_secret_version.s["db-server-ca"].version
          path    = "server-ca.pem"
          mode    = 292 # 0444
        }
      }
    }
  }

  depends_on = [
    google_secret_manager_secret_version.s,
    google_secret_manager_secret_iam_member.readers,
  ]
}

# ── One-off database setup job ────────────────────────────────────────────────
# Not run by Terraform: run it once with the db_setup_command output.

resource "google_cloud_run_v2_job" "db_setup" {
  name                = "${var.name}-db-setup"
  location            = var.region
  deletion_protection = false

  template {
    task_count = 1

    template {
      service_account = google_service_account.db_setup.email
      max_retries     = 1
      timeout         = "900s"

      vpc_access {
        egress = "PRIVATE_RANGES_ONLY"
        network_interfaces {
          network    = local.vpc_access.network
          subnetwork = local.vpc_access.subnetwork
        }
      }

      containers {
        name    = "db-setup"
        image   = var.psql_image
        command = ["sh", "-c"]
        args    = [file("${path.module}/db-setup.sh")]

        resources {
          limits = {
            cpu    = "1"
            memory = "512Mi"
          }
        }

        env {
          name  = "PGHOST"
          value = google_sql_database_instance.pg.private_ip_address
        }
        env {
          name  = "PGPORT"
          value = "5432"
        }
        env {
          name  = "PGDATABASE"
          value = google_sql_database.palace.name
        }
        env {
          name  = "PGUSER"
          value = google_sql_user.postgres.name
        }
        env {
          name  = "PGSSLMODE"
          value = "verify-ca"
        }
        env {
          name  = "PGSSLROOTCERT"
          value = local.db_ca_file
        }
        env {
          name = "PGPASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.s["db-admin-password"].secret_id
              version = google_secret_manager_secret_version.s["db-admin-password"].version
            }
          }
        }
        env {
          name = "APP_DB_PASSWORD"
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.s["db-app-password"].secret_id
              version = google_secret_manager_secret_version.s["db-app-password"].version
            }
          }
        }

        volume_mounts {
          name       = "db-ca"
          mount_path = local.db_ca_dir
        }
      }

      volumes {
        name = "db-ca"
        secret {
          secret = google_secret_manager_secret.s["db-server-ca"].secret_id
          items {
            version = google_secret_manager_secret_version.s["db-server-ca"].version
            path    = "server-ca.pem"
            mode    = 292 # 0444
          }
        }
      }
    }
  }

  depends_on = [
    google_secret_manager_secret_version.s,
    google_secret_manager_secret_iam_member.readers,
  ]
}
