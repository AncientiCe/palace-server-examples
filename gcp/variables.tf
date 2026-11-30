variable "project_id" {
  description = "Google Cloud project to deploy into. Billing must be enabled."
  type        = string
}

variable "region" {
  description = "Region for Cloud Run, Cloud SQL and the subnet, for example europe-west3 (Frankfurt) or us-central1 (Iowa)."
  type        = string
  default     = "europe-west3"
}

variable "name" {
  description = "Prefix for every resource name. Lowercase letters, digits and hyphens, at most 20 characters."
  type        = string
  default     = "palace"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "Use lowercase letters, digits and hyphens, start with a letter, at most 20 characters."
  }
}

variable "palace_version" {
  description = "Palace Server image tag to run."
  type        = string
  default     = "0.8.2"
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
  description = "Full hostname for Palace, for example palace.yourco.com."
  type        = string
}

variable "manage_dns" {
  description = "Create the A record in an existing Cloud DNS managed zone (dns_zone_name). Set to false and create the record yourself from the lb_ip output."
  type        = bool
  default     = true
}

variable "dns_zone_name" {
  description = "Name (not DNS name) of the Cloud DNS managed zone that contains var.domain, for example yourco-com. Used only when manage_dns is true."
  type        = string
  default     = ""
}

variable "enable_bootstrap" {
  description = "Allow POST /bootstrap with the bootstrap token. Set to false after you create the first admin."
  type        = bool
  default     = true
}

variable "deploy_service" {
  description = "Create the Palace Cloud Run service. The first apply runs with false, because Palace cannot start before the database setup job has run."
  type        = bool
  default     = true
}

# ── Network ───────────────────────────────────────────────────────────────────

variable "subnet_cidr" {
  description = "Range of the subnet Cloud Run sends private traffic from (Direct VPC egress). At least /26; /24 leaves room for scaling and revisions."
  type        = string
  default     = "10.40.0.0/24"
}

variable "psa_address" {
  description = "First address of the range reserved for Cloud SQL's private IP (Private Service Access). Must be private and not overlap subnet_cidr."
  type        = string
  default     = "10.41.0.0"
}

variable "psa_prefix_length" {
  description = "Prefix length of the Private Service Access range. /20 is plenty for one Cloud SQL instance; /24 is the minimum."
  type        = number
  default     = 20
}

# ── Palace Server on Cloud Run ────────────────────────────────────────────────

variable "min_instances" {
  description = "Instances that always run. At least 2: Palace runs a background embedding worker, so it must never scale to zero."
  type        = number
  default     = 2

  validation {
    condition     = var.min_instances >= 1
    error_message = "Palace must keep at least one instance running."
  }
}

variable "max_instances" {
  description = "Upper limit for autoscaling. Each instance opens up to 10 database connections; keep max_instances x 10 well under the tier's max_connections (100 for db-custom-1-3840)."
  type        = number
  default     = 4
}

variable "palace_cpu" {
  description = "vCPUs for the Palace container."
  type        = string
  default     = "1"
}

variable "palace_memory" {
  description = "Memory for the Palace container. Palace uses about 115 MiB idle and about 500 MiB at peak."
  type        = string
  default     = "1Gi"
}

variable "proxy_image" {
  description = "Image of the ingress proxy sidecar that blocks /metrics and guards /bootstrap."
  type        = string
  default     = "nginxinc/nginx-unprivileged:1.27-alpine"
}

variable "proxy_cpu" {
  description = "vCPUs for the proxy sidecar."
  type        = string
  default     = "0.5"
}

variable "proxy_memory" {
  description = "Memory for the proxy sidecar."
  type        = string
  default     = "256Mi"
}

variable "request_timeout" {
  description = "Longest a single request may run on Cloud Run. The proxy allows up to 3600s, so keep this at or below that."
  type        = string
  default     = "3600s"
}

variable "psql_image" {
  description = "Image with psql for the one-off database setup job."
  type        = string
  default     = "postgres:17"
}

# ── Database ──────────────────────────────────────────────────────────────────

variable "database_version" {
  description = "Cloud SQL for PostgreSQL version."
  type        = string
  default     = "POSTGRES_17"
}

variable "db_tier" {
  description = "Cloud SQL machine type (Enterprise edition). db-custom-1-3840 is the smallest dedicated-core type (1 vCPU, 3.75 GB, 100 connections). Shared-core db-f1-micro and db-g1-small are cheaper but excluded from the SLA."
  type        = string
  default     = "db-custom-1-3840"
}

variable "db_availability_type" {
  description = "ZONAL (single zone) or REGIONAL (standby in a second zone, about doubles the database price)."
  type        = string
  default     = "ZONAL"

  validation {
    condition     = contains(["ZONAL", "REGIONAL"], var.db_availability_type)
    error_message = "Use ZONAL or REGIONAL."
  }
}

variable "db_disk_size_gb" {
  description = "Initial SSD storage in GB. Grows automatically."
  type        = number
  default     = 10
}

variable "db_backup_retention" {
  description = "Number of daily backups to keep. Point-in-time recovery covers the last 7 days."
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Block deleting the database. Set to false and apply before terraform destroy."
  type        = bool
  default     = true
}
