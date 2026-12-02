# Contributing

Coding agents: read [AGENTS.md](AGENTS.md) first. Humans: [README.md](README.md).

1. Use a branch and open a pull request against `main`; keep commits small and reviewable.
2. Before opening it, run the checks for what you changed (commands in [AGENTS.md](AGENTS.md)):
   unit tests, `ruff check`, `pyright`, `agentengine agent validate`, and for Terraform
   `terraform fmt -check && terraform validate`.
3. Change deploy behavior only through the release flow in README sections 7 and 8. A `v*.*.*` tag deploys the live agent.
4. Do not add secrets, state files or generated files. Do not claim something works that the README marks "not run".
5. Update README.md (verified table, troubleshooting) when behavior or commands change.
