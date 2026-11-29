variable "name" {
  description = "Prefix for every resource name. Lowercase letters, digits and hyphens, at most 20 characters."
  type        = string
  default     = "palace"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "Use lowercase letters, digits and hyphens, start with a letter, at most 20 characters."
  }
}

variable "region" {
  description = "AWS region, for example eu-central-1 or us-east-1."
  type        = string
  default     = "eu-central-1"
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
  description = "Full hostname for Palace, for example palace.yourco.com."
  type        = string
}

variable "route53_zone_name" {
  description = "Public Route 53 hosted zone that contains var.domain, for example yourco.com. Used for the certificate check and the alias record."
  type        = string
}

variable "enable_bootstrap" {
  description = "Allow POST /bootstrap through the load balancer with the bootstrap token. Set to false after you create the first admin."
  type        = bool
  default     = true
}

# ── Network ───────────────────────────────────────────────────────────────────

variable "vpc_cidr" {
  description = "Address range of the new VPC. Two public and two private /20 subnets are carved from it."
  type        = string
  default     = "10.40.0.0/16"
}

# ── Palace Server tasks ───────────────────────────────────────────────────────

variable "cpu_architecture" {
  description = "ARM64 (Graviton, about 20% cheaper) or X86_64. The Palace image is published for both."
  type        = string
  default     = "ARM64"

  validation {
    condition     = contains(["ARM64", "X86_64"], var.cpu_architecture)
    error_message = "Use ARM64 or X86_64."
  }
}

variable "task_cpu" {
  description = "CPU units per Palace task (1024 = 1 vCPU)."
  type        = number
  default     = 512
}

variable "task_memory" {
  description = "Memory per Palace task in MiB. Palace uses about 115 MiB idle and about 500 MiB at peak."
  type        = number
  default     = 1024
}

variable "desired_count" {
  description = "Number of Palace tasks. Two spread across both availability zones."
  type        = number
  default     = 2
}

variable "log_retention_days" {
  description = "Days to keep container logs in CloudWatch."
  type        = number
  default     = 30
}

variable "curl_image" {
  description = "Image of the small init container that downloads the RDS certificate bundle."
  type        = string
  default     = "curlimages/curl:8.11.1"
}

variable "psql_image" {
  description = "Image with psql for the one-off database setup task."
  type        = string
  default     = "public.ecr.aws/docker/library/postgres:17"
}

# ── Database ──────────────────────────────────────────────────────────────────

variable "pg_version" {
  description = "PostgreSQL major version on RDS."
  type        = string
  default     = "17"
}

variable "db_instance_class" {
  description = "RDS instance class. db.t4g.micro suits small teams; db.t4g.small for more headroom."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Initial database storage in GB (gp3)."
  type        = number
  default     = 20
}

variable "db_max_allocated_storage" {
  description = "Upper limit for storage autoscaling in GB."
  type        = number
  default     = 100
}

variable "db_multi_az" {
  description = "Run a standby in a second availability zone (about doubles the database price)."
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "Days of automated backups and point-in-time recovery."
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Block deleting the database. Set to false and apply before terraform destroy."
  type        = bool
  default     = true
}
