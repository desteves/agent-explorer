locals {
  srv_host = replace(mongodbatlas_advanced_cluster.this.connection_strings.standard_srv, "mongodb+srv://", "")
}

output "db_username" {
  value = mongodbatlas_database_user.agent.username
}

output "mongodb_uri" {
  description = "Connection string for MONGODB_URI (.env and `agentengine secret set MONGODB_URI`)."
  value       = "mongodb+srv://${mongodbatlas_database_user.agent.username}:${random_password.db_user.result}@${local.srv_host}/${var.database_names[0]}?retryWrites=true&w=majority"
  sensitive   = true
}

output "atlas_service_account_client_id" {
  description = "Value for MONGODB_ATLAS_CLIENT_ID (empty unless create_atlas_service_account = true)."
  value       = try(mongodbatlas_service_account.agentengine[0].client_id, null)
}

output "atlas_service_account_client_secret" {
  description = "Value for MONGODB_ATLAS_CLIENT_SECRET. Sensitive."
  value       = try(mongodbatlas_service_account_secret.agentengine[0].secret, null)
  sensitive   = true
}
