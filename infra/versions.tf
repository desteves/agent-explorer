terraform {
  required_version = ">= 1.6"

  required_providers {
    mongodbatlas = {
      source  = "mongodb/mongodbatlas"
      version = "~> 2.22"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# Credentials come from the environment, never from files:
#   export MONGODB_ATLAS_PUBLIC_KEY=...
#   export MONGODB_ATLAS_PRIVATE_KEY=...
provider "mongodbatlas" {}
