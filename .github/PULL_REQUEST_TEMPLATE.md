## What and why

## Checks run
- [ ] Unit tests, `ruff`, `pyright`, `agentengine agent validate` (agent changes)
- [ ] `terraform fmt -check && terraform validate` (infra changes)
- [ ] README updated if commands or verified status changed

## Safety
- [ ] No secrets, `.env*`, `terraform.tfvars` or state in this diff
- [ ] No version bump or tag unless this is a release (`version:` in `agent.yaml` and `app_version` in `main.py` stay equal)
