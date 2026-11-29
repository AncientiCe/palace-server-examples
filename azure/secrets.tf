# Every secret lives in Key Vault (RBAC mode). Container Apps reads them with
# a user-assigned managed identity at start; they never appear in the app
# definition. Each identity may read only the secrets it needs.
# Terraform state also holds them, so keep state in an encrypted backend.

data "azurerm_client_config" "current" {}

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
  # Key Vault names are global and at most 24 characters.
  key_vault_name = "${trim(substr(var.name, 0, 13), "-")}-kv-${random_string.suffix.result}"

  # The server certificate chains to DigiCert Global Root G2 / Microsoft RSA
  # Root Certificate Authority 2017, both in the Palace image's CA bundle.
  # The private DNS zone resolves the public server name to a private address,
  # so the host name in the certificate still matches.
  app_db_url = format(
    "postgres://palace_app:%s@%s:5432/%s?sslmode=verify-full&sslrootcert=%s",
    random_password.app_db.result,
    azurerm_postgresql_flexible_server.pg.fqdn,
    azurerm_postgresql_flexible_server_database.palace.name,
    "/etc/ssl/certs/ca-certificates.crt",
  )

  palace_secrets = {
    license-key  = var.license_key
    jwt-secret   = random_id.jwt_secret.hex
    database-url = local.app_db_url
  }

  setup_secrets = {
    db-admin-password = random_password.db_admin.result
    db-app-password   = random_password.app_db.result
  }
}

resource "azurerm_key_vault" "main" {
  name                = local.key_vault_name
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  tags = local.tags
}

# Lets whoever runs Terraform write the secrets.
resource "azurerm_role_assignment" "deployer_secrets" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# New role assignments take a little while to apply everywhere.
resource "time_sleep" "deployer_rbac" {
  create_duration = "60s"
  depends_on      = [azurerm_role_assignment.deployer_secrets]
}

resource "azurerm_key_vault_secret" "palace" {
  for_each = toset(["license-key", "jwt-secret", "database-url"])

  name         = each.key
  value        = local.palace_secrets[each.key]
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [time_sleep.deployer_rbac]
}

resource "azurerm_key_vault_secret" "setup" {
  for_each = toset(["db-admin-password", "db-app-password"])

  name         = each.key
  value        = local.setup_secrets[each.key]
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [time_sleep.deployer_rbac]
}

resource "azurerm_key_vault_secret" "bootstrap_token" {
  name         = "bootstrap-token"
  value        = random_id.bootstrap_token.hex
  key_vault_id = azurerm_key_vault.main.id

  depends_on = [time_sleep.deployer_rbac]
}

# ── Identities ────────────────────────────────────────────────────────────────

resource "azurerm_user_assigned_identity" "palace" {
  name                = "${var.name}-app"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  tags = local.tags
}

resource "azurerm_user_assigned_identity" "db_setup" {
  name                = "${var.name}-db-setup"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  tags = local.tags
}

# Key Vault Secrets User on single secrets, not the whole vault.
resource "azurerm_role_assignment" "palace_secrets" {
  for_each = merge(
    { for k, s in azurerm_key_vault_secret.palace : k => s.resource_versionless_id },
    { bootstrap-token = azurerm_key_vault_secret.bootstrap_token.resource_versionless_id },
  )

  scope                = each.value
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.palace.principal_id
}

resource "azurerm_role_assignment" "setup_secrets" {
  for_each = { for k, s in azurerm_key_vault_secret.setup : k => s.resource_versionless_id }

  scope                = each.value
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.db_setup.principal_id
}

resource "time_sleep" "workload_rbac" {
  create_duration = "60s"
  depends_on = [
    azurerm_role_assignment.palace_secrets,
    azurerm_role_assignment.setup_secrets,
  ]
}
