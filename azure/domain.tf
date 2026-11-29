# Custom domain with a free managed certificate.
#
# Azure checks two DNS records before it accepts the host name:
#   CNAME  <domain>         -> the app's default *.azurecontainerapps.io name
#   TXT    asuid.<domain>   -> the environment's domain verification ID
# With manage_dns = true Terraform creates both in your Azure DNS zone and
# adds the host name in the same apply. Otherwise it outputs them
# (dns_records); create them, set dns_records_ready = true and apply again.
#
# The managed certificate is then issued and bound once with the
# bind_certificate_command output (az CLI). Azure renews it on its own.
# Terraform ignores the binding afterwards, as the azurerm docs recommend.

data "azurerm_dns_zone" "main" {
  count = var.manage_dns ? 1 : 0

  name                = var.dns_zone_name
  resource_group_name = var.dns_zone_resource_group
}

locals {
  app_fqdn = azurerm_container_app.palace.ingress[0].fqdn

  # Record name relative to the zone, for example "palace" for
  # palace.yourco.com in yourco.com.
  dns_record_name = var.manage_dns ? trimsuffix(var.domain, ".${var.dns_zone_name}") : var.domain

  add_custom_domain = var.manage_dns || var.dns_records_ready
}

resource "azurerm_dns_cname_record" "palace" {
  count = var.manage_dns ? 1 : 0

  name                = local.dns_record_name
  zone_name           = data.azurerm_dns_zone.main[0].name
  resource_group_name = data.azurerm_dns_zone.main[0].resource_group_name
  ttl                 = 300
  record              = local.app_fqdn
}

resource "azurerm_dns_txt_record" "asuid" {
  count = var.manage_dns ? 1 : 0

  name                = "asuid.${local.dns_record_name}"
  zone_name           = data.azurerm_dns_zone.main[0].name
  resource_group_name = data.azurerm_dns_zone.main[0].resource_group_name
  ttl                 = 300

  record {
    value = azurerm_container_app_environment.main.custom_domain_verification_id
  }
}

resource "azurerm_container_app_custom_domain" "palace" {
  count = local.add_custom_domain ? 1 : 0

  name             = var.domain
  container_app_id = azurerm_container_app.palace.id

  lifecycle {
    # The managed certificate is bound outside Terraform (see above).
    ignore_changes = [certificate_binding_type, container_app_environment_certificate_id]
  }

  depends_on = [
    azurerm_dns_cname_record.palace,
    azurerm_dns_txt_record.asuid,
  ]
}
