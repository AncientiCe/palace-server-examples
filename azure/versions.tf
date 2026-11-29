terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.80"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }
}

# Uses your Azure CLI login (az login) or the usual ARM_* environment
# variables. Set the subscription with ARM_SUBSCRIPTION_ID or
# var.subscription_id.
provider "azurerm" {
  subscription_id = var.subscription_id

  features {
    key_vault {
      # Keep deleted secrets recoverable instead of purging them on destroy.
      purge_soft_delete_on_destroy = false
    }
  }
}
