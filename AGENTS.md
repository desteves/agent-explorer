# AGENTS.md

Instructions for coding agents working in this repo. Humans: see [README.md](README.md).

## What this is

A setup guide plus working code for an Atlas Agent Engine agent (Google ADK + Python, memory on), its Atlas
cluster (Terraform), and tests. It documents the **Public Preview** setup experience as of 2026-12-01
(CLI 0.1.128). Preview behavior changes: check <https://www.mongodb.com/docs/agentengine/llms.txt> and fetch
only the pages you need before trusting remembered CLI flags. README.md lists what is verified and what is not.
Never claim something works that README marks "not run".

## LLM provider

`LLM_PROVIDER` (`openrouter` default on branch `feature/openrouter-llm`, or `grove`) selects the backend in `llm.py`.
OpenRouter: `OPENROUTER_API_KEY`, `OPENROUTER_MODEL`. Grove (Azure OpenAI-compatible, `api-key` header): `LLM_API_KEY`,
`OPENAI_BASE_URL`. Switch extraction config and egress with `scripts/set-llm-provider.sh`. OpenRouter passed the local gate (`predeploy.sh --isolated`, 2026-12-09) and deployed as v1.1.0 (r11); a cloud invoke used the date tool.
Cloud memory extraction is not confirmed. The platform accepts only fixed
`extraction_llm.api_key_secret` names, so extraction uses `OPENAI_API_KEY` (holding the OpenRouter key). GitHub Actions needs no LLM secrets.

## Hard rules

1. **Never print, log, commit, or paste secrets.** That covers `LLM_API_KEY`, `VOYAGE_API_KEY`,
   `OPENAI_BASE_URL` (the LLM gateway URL), `MONGODB_URI` (contains a password), Atlas API keys, and Terraform state. Mask before showing output
   (for example `sed -E 's#(://[^:]+:)[^@/]+@#\1<pw>@#g'`). Write secrets straight into gitignored files; do not echo them.
   If the user pastes a secret into chat, do not repeat it, and tell them to rotate it.
2. **Never commit** `.env`, `.env.*` (except `*.example`), `terraform.tfvars`, `*.tfstate*`, `.terraform/`, `.venv/`, `.agentengine/`.
3. **Ask before costly or destructive actions**: `terraform apply` (bills an M10), `terraform destroy`,
   `agentengine deploy`, `agentengine dev clean`, `docker system prune`, deleting directories, pushing, or force-pushing.
   Show `terraform plan` output first. Do not use `-auto-approve` unless the user says so.
4. **Do not work around sandbox or permission blocks.** If a command fails because the environment blocks it
   (Docker socket, local ports, TLS, network hosts), say so and give the user the exact command to run.
5. **Start every `cd` from `$REPO_ROOT`** in commands you show the user (for example `cd "$REPO_ROOT/infra"`), never a relative path or a hardcoded personal path; terminal tabs start in different directories.
6. **Never trigger or edit the deploy workflow's behavior casually.** Pushing a `v*.*.*` tag deploys to the live agent. Do not create tags, push, or run the workflow unless the user asks. Service-account credentials live only in GitHub Actions secrets (repository secrets here; an environment where the plan allows it); never write them to files or print them.
7. Do not weaken `database_names`/roles or widen `ip_access_list` (for example `0.0.0.0/0`) without asking.

## Commands

Repo root: `$REPO_ROOT` (`export REPO_ROOT="$(git rev-parse --show-toplevel)"` in each terminal tab). Agent dir: `atlas-agent/agents/atlas-agent`.

| Task | Command |
|---|---|
| Unit tests | `uv run --python 3.11 --group dev pytest tests/unit -v` (agent dir) |
| Lint / types | `uv run --python 3.11 --group dev ruff check src tests` and `... pyright` |
| Validate config | `agentengine agent validate` |
| Run locally | `agentengine dev up` (Docker running; UI `http://localhost:3000`) |
| e2e | `scripts/e2e.sh` (needs the stack running), about 3 minutes |
| Full gate before deploy | `scripts/predeploy.sh --isolated` |
| Terraform | in `infra/`: `set -a && source .env && set +a`, then `terraform fmt -check && terraform validate && terraform plan` |

Always pin Python 3.11 for `uv` (`--python 3.11`); the host's newest Python can fail building dependencies.

## Conventions

- Agent code: `atlas-agent/agents/atlas-agent/src/agent_atlas_agent/`. Tools register in `tools.py`; use
  `app.get_current_user_id()`, never a hardcoded user id. Model setup lives in `llm.py`.
- Every invoke must carry a `user_id` while memory is enabled, or the turn fails with `runtime_lost`.
- Tests: unit tests use fakes (no network/Docker/model); e2e tests hit the real stack, use a fresh `user_id` per test, and keep assertions loose because LLM output varies.
- Change behavior, then run: unit tests, `ruff`, `pyright`, `agentengine agent validate`; run e2e before deploying.
- Terraform: provider `mongodb/mongodbatlas ~> 2.22`; `connection_strings` is an **object** (`connection_strings.standard_srv`).
  Run `terraform fmt` and keep `.terraform.lock.hcl` committed.
- Every cloud deploy is a release: pass the gate, bump the version (`agentengine agent bump-version <patch|minor|major>`), commit, deploy, then tag `v<version>`. The platform does not keep git history. Follow README section 7; `scripts/release.sh` automates it but only run it when the user asks. The version lives in two places (`version:` in `agent.yaml` and `app_version` in `src/agent_atlas_agent/main.py`, both 1.0.0); keep them equal.
- Prefer small, reviewable commits; do not commit generated or secret files (see rule 2).

## Debugging checklist

1. Read the failing container's own logs (`docker logs atlas-agent-app-1`, `atlas-agent-memory-server`), filtered with `--since 15m`.
   The CLI log (`~/Library/Logs/agentengine/`) usually does not include container output.
2. Match the symptom against the troubleshooting table in README.md before inventing a theory.
3. Verify a fix with a real request or the test suite, not by assumption.
