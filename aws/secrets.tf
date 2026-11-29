# Every secret Palace needs lives in Secrets Manager. ECS injects them into
# the containers at start; they never appear in the task definition.
# Terraform state also holds them, so keep state in an encrypted backend.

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
  # The RDS certificate bundle is downloaded into this path by the rds-ca
  # init container (see ecs.tf).
  rds_ca_dir  = "/rds-ca"
  rds_ca_file = "${local.rds_ca_dir}/rds-ca.pem"

  app_db_url = format(
    "postgres://palace_app:%s@%s:%d/%s?sslmode=verify-full&sslrootcert=%s",
    random_password.app_db.result,
    aws_db_instance.pg.address,
    aws_db_instance.pg.port,
    aws_db_instance.pg.db_name,
    local.rds_ca_file,
  )
}

resource "aws_secretsmanager_secret" "license_key" {
  name_prefix = "${var.name}/license-key-"
}

resource "aws_secretsmanager_secret_version" "license_key" {
  secret_id     = aws_secretsmanager_secret.license_key.id
  secret_string = var.license_key
}

resource "aws_secretsmanager_secret" "jwt_secret" {
  name_prefix = "${var.name}/jwt-secret-"
}

resource "aws_secretsmanager_secret_version" "jwt_secret" {
  secret_id     = aws_secretsmanager_secret.jwt_secret.id
  secret_string = random_id.jwt_secret.hex
}

resource "aws_secretsmanager_secret" "bootstrap_token" {
  name_prefix = "${var.name}/bootstrap-token-"
}

resource "aws_secretsmanager_secret_version" "bootstrap_token" {
  secret_id     = aws_secretsmanager_secret.bootstrap_token.id
  secret_string = random_id.bootstrap_token.hex
}

# palace_app's password on its own, for the setup task.
resource "aws_secretsmanager_secret" "app_db_password" {
  name_prefix = "${var.name}/db-app-password-"
}

resource "aws_secretsmanager_secret_version" "app_db_password" {
  secret_id     = aws_secretsmanager_secret.app_db_password.id
  secret_string = random_password.app_db.result
}

# The full connection string Palace uses.
resource "aws_secretsmanager_secret" "database_url" {
  name_prefix = "${var.name}/database-url-"
}

resource "aws_secretsmanager_secret_version" "database_url" {
  secret_id     = aws_secretsmanager_secret.database_url.id
  secret_string = local.app_db_url
}
