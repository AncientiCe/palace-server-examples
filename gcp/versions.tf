terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# Uses your Application Default Credentials (gcloud auth application-default
# login) or GOOGLE_APPLICATION_CREDENTIALS.
provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = {
    project    = var.name
    managed-by = "terraform"
  }
}
