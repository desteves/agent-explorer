# Dedicated M10 replica set for the agent (Atlas Search / memory server need M10+).
resource "mongodbatlas_advanced_cluster" "this" {
  project_id   = var.project_id
  name         = var.cluster_name
  cluster_type = "REPLICASET"

  replication_specs = [{
    region_configs = [{
      provider_name = var.cloud_provider
      region_name   = var.region
      priority      = 7
      electable_specs = {
        instance_size = "M10"
        node_count    = 3
      }
    }]
  }]
}

resource "random_password" "db_user" {
  length  = 32
  special = false # avoids URL-encoding issues in the connection string
}

# Database user scoped to one database and to this one cluster.
#  - readWrite: data access for the agent and memory server
#  - dbAdmin:   index management (the memory server creates ~10 Atlas Search indexes)
resource "mongodbatlas_database_user" "agent" {
  project_id         = var.project_id
  username           = var.db_username
  password           = random_password.db_user.result
  auth_database_name = "admin"

  # App database plus the memory server's own databases (mdb_memory_<id>, mdb_store_<id>).
  dynamic "roles" {
    for_each = toset(var.database_names)
    content {
      role_name     = "readWrite"
      database_name = roles.value
    }
  }

  # dbAdmin: index management (the memory server creates ~10 Atlas Search indexes).
  dynamic "roles" {
    for_each = toset(var.database_names)
    content {
      role_name     = "dbAdmin"
      database_name = roles.value
    }
  }

  # Broad option: covers any database name (e.g. the deployed project's IDs).
  dynamic "roles" {
    for_each = var.grant_any_database ? ["readWriteAnyDatabase", "dbAdminAnyDatabase"] : []
    content {
      role_name     = roles.value
      database_name = "admin"
    }
  }

  depends_on = [mongodbatlas_advanced_cluster.this]

  scopes {
    name = var.cluster_name
    type = "CLUSTER"
  }
}

resource "mongodbatlas_project_ip_access_list" "this" {
  for_each   = toset(var.ip_access_list)
  project_id = var.project_id
  cidr_block = each.value
  comment    = "Managed by Terraform (agentengine)"
}

# Atlas service account for `agentengine atlas ...` (MONGODB_ATLAS_CLIENT_ID / MONGODB_ATLAS_CLIENT_SECRET).
# Opt-in. The secret is stored in Terraform state, so keep state private (see README Security).
resource "mongodbatlas_service_account" "agentengine" {
  count                  = var.create_atlas_service_account ? 1 : 0
  org_id                 = var.org_id
  name                   = var.atlas_service_account_name
  description            = "Used by the agentengine CLI to link this project's cluster"
  roles                  = ["ORG_MEMBER"]
  without_initial_secret = true
}

resource "mongodbatlas_service_account_secret" "agentengine" {
  count                      = var.create_atlas_service_account ? 1 : 0
  org_id                     = var.org_id
  client_id                  = mongodbatlas_service_account.agentengine[0].client_id
  secret_expires_after_hours = var.atlas_service_account_secret_hours
}

resource "mongodbatlas_service_account_project_assignment" "agentengine" {
  count      = var.create_atlas_service_account ? 1 : 0
  project_id = var.project_id
  client_id  = mongodbatlas_service_account.agentengine[0].client_id
  roles      = ["GROUP_OWNER"]
}
