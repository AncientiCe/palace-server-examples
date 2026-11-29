output "url" {
  description = "Palace Server URL for your clients."
  value       = "https://${var.domain}"
}

output "droplet_ip" {
  description = "Public IPv4 of the droplet. Point your DNS here if manage_dns is false."
  value       = digitalocean_droplet.palace.ipv4_address
}

output "bootstrap_command" {
  description = "Run once to create the first admin (edit the three values)."
  value       = "ssh root@${digitalocean_droplet.palace.ipv4_address} /opt/palace/bootstrap.sh 'Your Co' yourco you@yourco.com"
}
