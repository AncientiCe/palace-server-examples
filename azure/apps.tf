# Container Apps: the environment in the virtual network, Palace Server with
# an ingress proxy sidecar, and the manually started database setup job.

resource "azurerm_log_analytics_workspace" "main" {
  name                = "${var.name}-logs"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days

  tags = local.tags
}

# Consumption workload profile only: no dedicated hardware, no plan fee.
resource "azurerm_container_app_environment" "main" {
  name                = "${var.name}-env"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  logs_destination           = "log-analytics"

  infrastructure_subnet_id           = azurerm_subnet.apps.id
  infrastructure_resource_group_name = "${azurerm_resource_group.main.name}-infra"
  internal_load_balancer_enabled     = false

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  tags = local.tags
}

# ── Palace Server ─────────────────────────────────────────────────────────────

locals {
  # Each replica: Palace (var.palace_cpu / var.palace_memory) plus the proxy
  # (0.25 vCPU / 0.5 GiB). The defaults add up to 0.75 vCPU / 1.5 GiB, a
  # valid Consumption size.
  proxy_cpu    = 0.25
  proxy_memory = "0.5Gi"

  palace_env = merge(
    {
      PALACE_PUBLIC_URL         = "https://${var.domain}"
      PALACE_DB_MAX_CONNECTIONS = "10"
    },
    var.monthly_license ? {
      PALACE_LICENSE_API_URL = "https://api.palacememory.com/api/licenses/validate"
    } : {},
  )

  # Environment variable => Container Apps secret name.
  palace_secret_env = merge(
    {
      DATABASE_URL       = "database-url"
      PALACE_LICENSE_KEY = "license-key"
      PALACE_JWT_SECRET  = "jwt-secret"
    },
    var.enable_bootstrap ? { PALACE_BOOTSTRAP_TOKEN = "bootstrap-token" } : {},
  )

  # Secrets the app reads from Key Vault (name => versionless secret URL).
  palace_kv_secrets = merge(
    { for k, s in azurerm_key_vault_secret.palace : k => s.versionless_id },
    var.enable_bootstrap ? { bootstrap-token = azurerm_key_vault_secret.bootstrap_token.versionless_id } : {},
  )
}

resource "azurerm_container_app" "palace" {
  name                         = var.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.palace.id]
  }

  dynamic "secret" {
    for_each = local.palace_kv_secrets
    content {
      name                = secret.key
      identity            = azurerm_user_assigned_identity.palace.id
      key_vault_secret_id = secret.value
    }
  }

  # Public HTTPS entry point. Traffic goes to the proxy on 8081, never
  # straight to Palace on 8080. Plain HTTP is redirected to HTTPS.
  ingress {
    external_enabled           = true
    target_port                = 8081
    transport                  = "http"
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # Never zero: the embedding worker runs inside the Palace process.
    min_replicas = var.min_replicas
    max_replicas = var.max_replicas

    container {
      name   = "palace-server"
      image  = "ghcr.io/ancientice/palace-server:${var.palace_version}"
      cpu    = var.palace_cpu
      memory = var.palace_memory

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
          name        = env.key
          secret_name = env.value
        }
      }

      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/healthz"
        interval_seconds        = 5
        failure_count_threshold = 30
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/healthz"
        interval_seconds        = 15
        failure_count_threshold = 3
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/readyz"
        interval_seconds        = 10
        failure_count_threshold = 3
        success_count_threshold = 1
      }
    }

    # Ingress proxy sidecar: blocks /metrics and gates /bootstrap
    # (proxy.conf.template), forwards everything else to 127.0.0.1:8080.
    container {
      name    = "proxy"
      image   = var.proxy_image
      cpu     = local.proxy_cpu
      memory  = local.proxy_memory
      command = ["sh", "-c", file("${path.module}/proxy-entrypoint.sh")]

      env {
        name  = "PROXY_CONF_TEMPLATE"
        value = file("${path.module}/proxy.conf.template")
      }

      dynamic "env" {
        for_each = var.enable_bootstrap ? ["bootstrap-token"] : []
        content {
          name        = "BOOTSTRAP_TOKEN"
          secret_name = env.value
        }
      }

      liveness_probe {
        transport = "TCP"
        port      = 8081
      }

      readiness_probe {
        transport = "TCP"
        port      = 8081
      }
    }
  }

  tags = local.tags

  depends_on = [time_sleep.workload_rbac]
}

# ── One-off database setup job ────────────────────────────────────────────────
# Not a service: start it with the db_setup_command output.

resource "azurerm_container_app_job" "db_setup" {
  name                         = "${var.name}-db-setup"
  location                     = azurerm_resource_group.main.location
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  workload_profile_name        = "Consumption"

  replica_timeout_in_seconds = 600
  replica_retry_limit        = 0

  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.db_setup.id]
  }

  dynamic "secret" {
    for_each = { for k, s in azurerm_key_vault_secret.setup : k => s.versionless_id }
    content {
      name                = secret.key
      identity            = azurerm_user_assigned_identity.db_setup.id
      key_vault_secret_id = secret.value
    }
  }

  template {
    container {
      name    = "db-setup"
      image   = var.psql_image
      cpu     = 0.25
      memory  = "0.5Gi"
      command = ["sh", "-c", file("${path.module}/db-setup.sh")]

      env {
        name  = "PGHOST"
        value = azurerm_postgresql_flexible_server.pg.fqdn
      }
      env {
        name  = "PGPORT"
        value = "5432"
      }
      env {
        name  = "PGDATABASE"
        value = azurerm_postgresql_flexible_server_database.palace.name
      }
      env {
        name  = "PGUSER"
        value = azurerm_postgresql_flexible_server.pg.administrator_login
      }
      env {
        name        = "PGPASSWORD"
        secret_name = "db-admin-password"
      }
      env {
        name        = "APP_DB_PASSWORD"
        secret_name = "db-app-password"
      }
      # Check the server certificate and host name against the image's
      # system CA bundle (libpq 16+).
      env {
        name  = "PGSSLMODE"
        value = "verify-full"
      }
      env {
        name  = "PGSSLROOTCERT"
        value = "system"
      }
    }
  }

  tags = local.tags

  depends_on = [time_sleep.workload_rbac]
}
