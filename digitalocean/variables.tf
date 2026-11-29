variable "name" {
  description = "Prefix for every resource name."
  type        = string
  default     = "palace"
}

variable "region" {
  description = "DigitalOcean region slug, for example fra1, ams3, nyc3."
  type        = string
  default     = "fra1"
}

variable "palace_version" {
  description = "Palace Server image tag to run."
  type        = string
  default     = "0.8.1"
}

variable "license_key" {
  description = "Your Palace license key."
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
  description = "Create the A record in DigitalOcean DNS. Needs dns_zone to be a domain in your DigitalOcean account."
  type        = bool
  default     = true
}

variable "dns_zone" {
  description = "DigitalOcean DNS domain that contains var.domain, for example yourco.com."
  type        = string
  default     = ""
}

variable "droplet_size" {
  description = "Droplet size slug. s-1vcpu-2gb is enough for small teams."
  type        = string
  default     = "s-1vcpu-2gb"
}

variable "droplet_backups" {
  description = "Weekly droplet backups (20% of the droplet price)."
  type        = bool
  default     = true
}

variable "database" {
  description = "\"managed\": DigitalOcean Managed PostgreSQL (daily backups, point-in-time recovery). \"droplet\": PostgreSQL in Docker on the droplet itself (cheapest; you look after backups and upgrades)."
  type        = string
  default     = "managed"

  validation {
    condition     = contains(["managed", "droplet"], var.database)
    error_message = "database must be \"managed\" or \"droplet\"."
  }
}

variable "db_size" {
  description = "Managed PostgreSQL size slug."
  type        = string
  default     = "db-s-1vcpu-1gb"
}

variable "pg_version" {
  description = "PostgreSQL major version."
  type        = string
  default     = "17"
}

variable "db_sslmode" {
  description = "sslmode for Palace's database connection. verify-full checks the certificate and hostname."
  type        = string
  default     = "verify-full"
}

variable "ssh_key_fingerprints" {
  description = "Fingerprints of SSH keys already added to your DigitalOcean account."
  type        = list(string)
}

variable "ssh_allowed_cidrs" {
  description = "Addresses allowed to SSH to the droplet, for example [\"203.0.113.4/32\"]."
  type        = list(string)
}
