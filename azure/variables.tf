variable "name" {
  description = "Prefix for every resource name. Lowercase letters, digits and hyphens, at most 20 characters."
  type        = string
  default     = "palace"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,18}[a-z0-9]$", var.name))
    error_message = "Use lowercase letters, digits and hyphens, start with a letter, end with a letter or digit, at most 20 characters."
  }
}

variable "subscription_id" {
  description = "Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region, for example germanywestcentral (Frankfurt) or eastus."
  type        = string
  default     = "germanywestcentral"
}

variable "palace_version" {
  description = "Palace Server image tag to run."
  type        = string
  default     = "0.8.1"
}

variable "license_key" {
  description = "Your Palace license key. Pass it with TF_VAR_license_key."
  type        = string
  sensitive   = true
}

variable "monthly_license" {
  description = "true for monthly plans: the server renews its license online."
  type        = bool
  default     = false
}

variable "domain" {
  description = "Full hostname for Palace, for example palace.yourco.com. Must be a subdomain: the free managed certificate is validated with a CNAME record."
  type        = string
}

variable "enable_bootstrap" {
  description = "Allow POST /bootstrap through the proxy with the bootstrap token. Set to false after you create the first admin."
  type        = bool
  default     = true
}

# ── DNS ───────────────────────────────────────────────────────────────────────

variable "manage_dns" {
  description = "Create the CNAME and asuid TXT records in an existing Azure DNS zone. If false, create them yourself from the dns_records output."
  type        = bool
  default     = true
}

variable "dns_zone_name" {
  description = "Existing public Azure DNS zone that contains var.domain, for example yourco.com. Used when manage_dns is true."
  type        = string
  default     = null
}

variable "dns_zone_resource_group" {
  description = "Resource group of the DNS zone. Used when manage_dns is true."
  type        = string
  default     = null
}

variable "dns_records_ready" {
  description = "Only when manage_dns is false: set to true once the records from the dns_records output exist, then apply again to add the custom domain."
  type        = bool
  default     = false
}

# ── Network ───────────────────────────────────────────────────────────────────

variable "vnet_cidr" {
  description = "Address range of the new virtual network."
  type        = string
  default     = "10.50.0.0/16"
}

variable "apps_subnet_cidr" {
  description = "Subnet for the Container Apps environment (at least /27)."
  type        = string
  default     = "10.50.0.0/23"
}

variable "db_subnet_cidr" {
  description = "Subnet for the PostgreSQL server."
  type        = string
  default     = "10.50.2.0/24"
}

# ── Palace Server ─────────────────────────────────────────────────────────────

variable "palace_cpu" {
  description = "vCPU for the Palace container. With the 0.25 vCPU proxy, the total per replica must be a valid Container Apps size (0.75, 1.0, 1.25 ...)."
  type        = number
  default     = 0.5
}

variable "palace_memory" {
  description = "Memory for the Palace container, twice the vCPU (for example 1Gi for 0.5 vCPU). Palace uses about 115 MiB idle and about 500 MiB at peak."
  type        = string
  default     = "1Gi"
}

variable "min_replicas" {
  description = "Replicas that always run. Keep at least 1: the embedding worker runs inside Palace, so it must not scale to zero."
  type        = number
  default     = 2

  validation {
    condition     = var.min_replicas >= 1
    error_message = "Palace must not scale to zero."
  }
}

variable "max_replicas" {
  description = "Upper limit for HTTP-based scaling. Each replica opens up to 10 database connections."
  type        = number
  default     = 3
}

variable "proxy_image" {
  description = "Image of the ingress proxy sidecar."
  type        = string
  default     = "nginxinc/nginx-unprivileged:1.27-alpine"
}

variable "psql_image" {
  description = "Image with psql for the database setup job. Needs libpq 16+ and a system CA bundle (sslrootcert=system)."
  type        = string
  default     = "postgres:17-alpine"
}

variable "log_retention_days" {
  description = "Days to keep container logs in Log Analytics."
  type        = number
  default     = 30
}

# ── Database ──────────────────────────────────────────────────────────────────

variable "pg_version" {
  description = "PostgreSQL major version."
  type        = string
  default     = "17"
}

variable "db_sku_name" {
  description = "Flexible Server compute size. B_Standard_B1ms (1 vCore, 2 GiB, 35 user connections) suits small teams; B_Standard_B2s for more headroom."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "db_storage_mb" {
  description = "Database storage in MB (32768 = 32 GB)."
  type        = number
  default     = 32768
}

variable "db_backup_retention_days" {
  description = "Days of automated backups and point-in-time recovery (7 to 35)."
  type        = number
  default     = 7
}

variable "db_delete_lock" {
  description = "Put a CanNotDelete lock on the database server. Set to false and apply before terraform destroy."
  type        = bool
  default     = true
}
