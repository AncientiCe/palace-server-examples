output "url" {
  description = "Palace Server URL for your clients."
  value       = "https://${var.domain}"
}

output "lb_ip" {
  description = "Load balancer IPv4 address. Point an A record for your domain here if manage_dns is false."
  value       = google_compute_global_address.lb.address
}

output "db_setup_command" {
  description = "Run once after the first apply: creates the extensions and the palace_app role."
  value = join(" ", [
    "gcloud run jobs execute ${google_cloud_run_v2_job.db_setup.name}",
    "--project ${var.project_id}",
    "--region ${var.region}",
    "--wait",
  ])
}

output "bootstrap_command" {
  description = "Run once from your machine to create the first admin (edit the three values)."
  value = var.enable_bootstrap ? join(" ", [
    "curl -sS -X POST https://${var.domain}/bootstrap",
    "-H \"X-Bootstrap-Token: $(terraform output -raw bootstrap_token)\"",
    "-H 'Content-Type: application/json'",
    "-d '{\"org_name\":\"Your Co\",\"org_slug\":\"yourco\",\"admin_email\":\"you@yourco.com\"}'",
  ]) : "Bootstrap is off (enable_bootstrap = false)."
}

output "bootstrap_token" {
  description = "Token for the X-Bootstrap-Token header. Read it with terraform output -raw bootstrap_token."
  value       = random_id.bootstrap_token.hex
  sensitive   = true
}

output "logs_command" {
  description = "Read the Palace Server logs."
  value       = "gcloud logging read 'resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${var.name}\"' --project ${var.project_id} --limit 50 --freshness 1h"
}
