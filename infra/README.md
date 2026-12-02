# infra: Atlas cluster and database user

Terraform for the dedicated M10 cluster and the agent's database user. Full walkthrough, role rationale and
troubleshooting are in the [root README](../README.md#4-provision-atlas-with-terraform-infra).

```bash
cd "$REPO_ROOT/infra"
cp .env.example .env                           # Atlas API keys (Project Owner); gitignored
cp terraform.tfvars.example terraform.tfvars   # project_id, cluster_name, database_names, ip_access_list
set -a && source .env && set +a                # repeat in every terminal tab
terraform init && terraform validate && terraform plan
terraform apply                                # bills an M10 while it exists
```

Resources: `mongodbatlas_advanced_cluster.this` (M10 x3, AWS `US_EAST_1` by default),
`random_password.db_user`, `mongodbatlas_database_user.agent` (roles: `readWrite` + `dbAdmin` on each of
`database_names`, plus `readWriteAnyDatabase` + `dbAdminAnyDatabase` when `grant_any_database = true`),
optional `mongodbatlas_project_ip_access_list.this`, and (opt-in, `create_atlas_service_account`) an Atlas service account with secret and Project Owner assignment for the `agentengine atlas` CLI. Output `mongodb_uri` is sensitive. State contains the
generated password: keep it out of git.
