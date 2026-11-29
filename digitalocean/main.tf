resource "digitalocean_vpc" "palace" {
  name   = "${var.name}-vpc"
  region = var.region
}

# ── Database ──────────────────────────────────────────────────────────────────

resource "digitalocean_database_cluster" "pg" {
  name                 = "${var.name}-pg"
  engine               = "pg"
  version              = var.pg_version
  size                 = var.db_size
  region               = var.region
  node_count           = 1
  private_network_uuid = digitalocean_vpc.palace.id
}

resource "digitalocean_database_db" "palace" {
  cluster_id = digitalocean_database_cluster.pg.id
  name       = "palace"
}

data "digitalocean_database_ca" "pg" {
  cluster_id = digitalocean_database_cluster.pg.id
}

# Only the Palace droplet can reach the database.
resource "digitalocean_database_firewall" "pg" {
  cluster_id = digitalocean_database_cluster.pg.id

  rule {
    type  = "droplet"
    value = digitalocean_droplet.palace.id
  }
}

# ── Secrets ───────────────────────────────────────────────────────────────────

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

# ── Droplet ───────────────────────────────────────────────────────────────────

locals {
  db_host = digitalocean_database_cluster.pg.private_host
  db_port = digitalocean_database_cluster.pg.port

  admin_db_url = format(
    "postgres://%s:%s@%s:%s/%s?sslmode=require",
    digitalocean_database_cluster.pg.user,
    digitalocean_database_cluster.pg.password,
    local.db_host,
    local.db_port,
    digitalocean_database_db.palace.name,
  )

  app_db_url = format(
    "postgres://palace_app:%s@%s:%s/%s?sslmode=%s&sslrootcert=/etc/palace/db-ca.crt",
    random_password.app_db.result,
    local.db_host,
    local.db_port,
    digitalocean_database_db.palace.name,
    var.db_sslmode,
  )
}

resource "digitalocean_droplet" "palace" {
  name       = "${var.name}-server"
  image      = "ubuntu-24-04-x64"
  region     = var.region
  size       = var.droplet_size
  vpc_uuid   = digitalocean_vpc.palace.id
  ssh_keys   = var.ssh_key_fingerprints
  backups    = var.droplet_backups
  monitoring = true

  user_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    domain          = var.domain
    palace_version  = var.palace_version
    license_key     = var.license_key
    monthly_license = var.monthly_license
    jwt_secret      = random_id.jwt_secret.hex
    bootstrap_token = random_id.bootstrap_token.hex
    app_db_url      = local.app_db_url
    admin_db_url    = local.admin_db_url
    app_db_password = random_password.app_db.result
    db_ca_cert      = data.digitalocean_database_ca.pg.certificate
  })

  # Changing cloud-init later must not replace a running server.
  lifecycle {
    ignore_changes = [user_data]
  }
}

resource "digitalocean_firewall" "palace" {
  name        = "${var.name}-fw"
  droplet_ids = [digitalocean_droplet.palace.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = var.ssh_allowed_cidrs
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "80"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  inbound_rule {
    protocol         = "udp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

# ── DNS ───────────────────────────────────────────────────────────────────────

resource "digitalocean_record" "palace" {
  count  = var.manage_dns ? 1 : 0
  domain = var.dns_zone
  type   = "A"
  name   = trimsuffix(var.domain, ".${var.dns_zone}")
  value  = digitalocean_droplet.palace.ipv4_address
  ttl    = 300
}
