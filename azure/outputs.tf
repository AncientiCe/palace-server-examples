output "url" {
  description = "Palace Server URL for your clients."
  value       = "https://${var.domain}"
}

output "app_fqdn" {
  description = "Default Container Apps host name. Works with HTTPS before your domain is bound."
  value       = local.app_fqdn
}

output "resource_group" {
  description = "Resource group that holds everything."
  value       = azurerm_resource_group.main.name
}

output "dns_records" {
  description = "Records the custom domain needs. Terraform creates them when manage_dns is true."
  value = {
    cname = {
      name  = var.domain
      type  = "CNAME"
      value = local.app_fqdn
    }
    txt = {
      name  = "asuid.${var.domain}"
      type  = "TXT"
      value = azurerm_container_app_environment.main.custom_domain_verification_id
    }
  }
}

output "bind_certificate_command" {
  description = "Run once after the custom domain is added: issues the free managed certificate and binds it."
  value = local.add_custom_domain ? join(" ", [
    "az containerapp hostname bind",
    "--resource-group ${azurerm_resource_group.main.name}",
    "--name ${azurerm_container_app.palace.name}",
    "--environment ${azurerm_container_app_environment.main.name}",
    "--hostname ${var.domain}",
    "--validation-method CNAME",
  ]) : "Create the dns_records first, set dns_records_ready = true and apply again."
}

output "db_setup_command" {
  description = "Run once after the first apply: creates the extensions and the palace_app role."
  value = join(" ", [
    "az containerapp job start",
    "--resource-group ${azurerm_resource_group.main.name}",
    "--name ${azurerm_container_app_job.db_setup.name}",
  ])
}

output "db_setup_status_command" {
  description = "Shows whether the setup job executions succeeded."
  value = join(" ", [
    "az containerapp job execution list",
    "--resource-group ${azurerm_resource_group.main.name}",
    "--name ${azurerm_container_app_job.db_setup.name}",
    "--output table",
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

output "log_analytics_workspace" {
  description = "Log Analytics workspace with the Palace, proxy and setup job logs."
  value       = azurerm_log_analytics_workspace.main.name
}
