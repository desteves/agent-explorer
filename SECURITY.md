# Security

This repo handles credentials (LLM and Voyage API keys, Atlas keys, a database URI, service-account secrets).
None of them belong in git, issues, pull requests, logs or chat.

- **Report a vulnerability or leaked secret** privately through GitHub's "Report a vulnerability" (Security tab),
  not a public issue. If a secret was exposed, rotate it first, then report.
- **Never commit** `.env`, `.env.*` (except `*.example`), `terraform.tfvars`, `*.tfstate*`, `.terraform/`,
  `.venv/`, `.agentengine/`. They are in `.gitignore`.
- Deploy credentials live only in the GitHub `production` environment. See
  [README section 8](README.md#8-deploy-from-github-actions-cicd) and [AGENTS.md](AGENTS.md).
