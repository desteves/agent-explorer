variable "project_id" {
  description = "Atlas project ID (24-char hex) in which the cluster is created."
  type        = string
}

variable "cluster_name" {
  description = "Name of the dedicated M10 cluster to create."
  type        = string
}

variable "database_names" {
  description = "Databases the user gets readWrite + dbAdmin on: the app database plus the memory server's mdb_memory_<id> and mdb_store_<id> (local dev IDs below; deployed projects use different IDs)."
  type        = list(string)
}

variable "grant_any_database" {
  description = "Also grant readWriteAnyDatabase + dbAdminAnyDatabase so any database name works (e.g. after deploy). Broader than least privilege."
  type        = bool
  default     = false
}

variable "db_username" {
  description = "Database user to create for the agent."
  type        = string
  default     = "agentengine"
}

variable "ip_access_list" {
  description = "CIDR blocks to add to the project IP access list (e.g. your IP for local dev). Leave empty to manage access elsewhere."
  type        = list(string)
  default     = []
}

variable "cloud_provider" {
  description = "Cloud provider for the cluster: AWS, GCP or AZURE."
  type        = string
  default     = "AWS"
}

variable "region" {
  description = "Atlas region name for the provider (e.g. US_EAST_1 for AWS, CENTRAL_US for Azure/GCP naming)."
  type        = string
  default     = "US_EAST_1"
}

variable "create_atlas_service_account" {
  description = "Create an Atlas service account (Project Owner on project_id) for `agentengine atlas` scripting. Needs org_id, and an API key with org-level rights to create service accounts."
  type        = bool
  default     = false
}

variable "org_id" {
  description = "Atlas organization id that owns project_id. Required when create_atlas_service_account = true."
  type        = string
  default     = ""
}

variable "atlas_service_account_name" {
  type    = string
  default = "agentengine-atlas-setup"
}

variable "atlas_service_account_secret_hours" {
  description = "Lifetime of the service account secret in hours (the org may cap this)."
  type        = number
  default     = 720
}
