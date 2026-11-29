# Azure Database for PostgreSQL Flexible Server with private access (VNet
# integration), TLS required, the vector and pgcrypto extensions allow-listed
# and 7 days of backups with point-in-time recovery. Palace connects as
# palace_app, which the db-setup job creates (db-setup.sh).

resource "random_password" "db_admin" {
  length  = 32
  special = false
}

resource "azurerm_postgresql_flexible_server" "pg" {
  name                = "${var.name}-pg-${random_string.suffix.result}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  version    = var.pg_version
  sku_name   = var.db_sku_name
  storage_mb = var.db_storage_mb

  administrator_login    = "palace_admin"
  administrator_password = random_password.db_admin.result

  delegated_subnet_id           = azurerm_subnet.db.id
  private_dns_zone_id           = azurerm_private_dns_zone.db.id
  public_network_access_enabled = false

  backup_retention_days        = var.db_backup_retention_days
  geo_redundant_backup_enabled = false

  authentication {
    password_auth_enabled         = true
    active_directory_auth_enabled = false
  }

  # Azure picks the availability zone on create; do not fight it later.
  lifecycle {
    ignore_changes = [zone]
  }

  tags = local.tags

  depends_on = [azurerm_private_dns_zone_virtual_network_link.db]
}

# `vector` and `pgcrypto` must be allow-listed before CREATE EXTENSION works.
resource "azurerm_postgresql_flexible_server_configuration" "extensions" {
  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.pg.id
  value     = "VECTOR,PGCRYPTO"
}

# On by default; set explicitly so nobody turns TLS off by accident. The two
# parameter updates run one after the other: the server accepts one at a time.
resource "azurerm_postgresql_flexible_server_configuration" "require_tls" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.pg.id
  value     = "ON"

  depends_on = [azurerm_postgresql_flexible_server_configuration.extensions]
}

resource "azurerm_postgresql_flexible_server_database" "palace" {
  name      = "palace"
  server_id = azurerm_postgresql_flexible_server.pg.id
  charset   = "UTF8"
  collation = "en_US.utf8"

  depends_on = [azurerm_postgresql_flexible_server_configuration.require_tls]
}

resource "azurerm_management_lock" "db" {
  count = var.db_delete_lock ? 1 : 0

  name       = "${var.name}-pg-no-delete"
  scope      = azurerm_postgresql_flexible_server.pg.id
  lock_level = "CanNotDelete"
  notes      = "Set db_delete_lock = false and apply before terraform destroy."
}
