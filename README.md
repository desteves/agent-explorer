# Atlas Agent Engine: setup, Atlas provisioning, testing, and deployment

> **Public Preview setup experience.** MongoDB Atlas Agent Engine is in Public Preview and intended
> for evaluation and prototyping. This repository records the setup experience **as of 2026-12-01
> (CLI 0.1.128, macOS arm64)**. Commands, flags, and behavior may change between preview releases.
> Where something was not verified it says so. Source of truth for the platform:
> <https://www.mongodb.com/docs/agentengine> (index for agents: <https://www.mongodb.com/docs/agentengine/llms.txt>).

This repo takes you from nothing to a working Google ADK agent with long-term memory, running locally
against its own Atlas cluster, with unit and end-to-end tests, a release flow, and a deployment to the platform.

**Using a coding agent?** Read [AGENTS.md](AGENTS.md) first. It has the rules (secrets, destructive
commands, what is verified) and the exact commands.

## LLM provider

`LLM_PROVIDER` selects the backend in `src/agent_atlas_agent/llm.py` (LiteLLM):

- `openrouter` (default on this branch): `OPENROUTER_API_KEY` + `OPENROUTER_MODEL` (an OpenRouter model id, for example
  `openai/gpt-4o-mini`). Bearer auth, no gateway URL needed.
- `grove`: the Grove gateway (Azure OpenAI-compatible, `api-key` header). `LLM_API_KEY` + `OPENAI_BASE_URL` (the URL is a
  **secret**: `.env` and a platform secret, not source). This is what the deployed v1.0.2 uses.

Memory extraction and egress are literal values in `atlas-agent/project-config.yaml` and `agent.yaml`. Switch both with:

```bash
cd "$REPO_ROOT/atlas-agent/agents/atlas-agent" && scripts/set-llm-provider.sh openrouter <model>   # or: grove
```

then set the secrets (`OPENROUTER_API_KEY`, `OPENROUTER_MODEL`, `LLM_PROVIDER`, and `OPENAI_API_KEY` holding the same OpenRouter key: the
platform only accepts fixed names for `extraction_llm.api_key_secret`, so extraction reads `OPENAI_API_KEY`), `agentengine memory configure && agentengine memory apply`,
and redeploy. Memory extraction config is project-wide, so it changes for every agent in the project. Rollback: run the script
with `grove`, re-apply memory config, redeploy the last good build. **OpenRouter verified locally only:** `scripts/predeploy.sh --isolated` passed (5 e2e tests, 2026-12-09) with
`OPENROUTER_MODEL=openrouter/free`. Not run on the platform: the cloud deploy, `memory configure/apply`, and the
extraction key (`api_key_secret: OPENAI_API_KEY`) are unverified. `OPENROUTER_API_KEY` is rejected there. Free models need guardrails/ZDR settings that allow them,
and free-model limits are 20 requests/minute and 50/day (1000/day after about $10 of credits).

## What is verified

| Area | Status |
|---|---|
| CLI install and login | Verified |
| Atlas M10 cluster + database user via Terraform (`infra/`) | Verified (apply succeeded) |
| `agentengine dev up` (hot-reload) with memory enabled | Verified |
| Local invoke (model + date tool + memory) | Verified |
| Lint, types, `agent validate`, 8 unit tests, 5 e2e tests | Verified (e2e: 5 passed in about 185 s) |
| Isolated-mode e2e (`scripts/e2e.sh --isolated`) | Verified (5 passed in about 203 s, after freeing Docker disk) |
| Full `scripts/predeploy.sh --isolated` run | Verified: ruff, pyright, `agent validate`, 8 unit tests, 5 isolated e2e (about 194 s) all passed in one run |
| Deploy to the platform (`agentengine deploy --build`) | Verified 2026-12-02: build succeeded, deployment `v1.0.0 (r2)` reached `succeeded`, all components ready, health `available`. Deployed invoke with the date tool returned correctly. Deployed memory save and recall verified on `v1.0.1` (a second invoke with the same `user_id` returned the saved favorite color) |
| `scripts/release.sh patch` (gate, bump, commit, confirm, deploy, tag) | Verified 2026-12-02: gate passed (8 unit, 5 isolated e2e), bumped to 1.0.1, deployed as `v1.0.1 (r3)` (`succeeded`), tag `v1.0.1` created. Deployed smoke test of 1.0.1 passed (date tool, memory recall) |
| OpenRouter provider (branch `feature/openrouter-llm`, v1.1.0) | Verified locally and in the cloud: full `scripts/predeploy.sh --isolated` passed 2026-12-09 (13 unit, 5 isolated e2e) with `OPENROUTER_MODEL=openrouter/free`. Platform: secrets stored; memory config rejected `OPENROUTER_API_KEY` as `api_key_secret` (fixed names only), so `OPENAI_API_KEY` is used; deployed as `v1.1.0 (r11)` (`deploy-2e056bb5`, succeeded). A cloud `agentengine invoke` called the date tool and returned 2026-12-10, so the agent runs on OpenRouter in the cloud. The free model's reasoning text leaked into the reply. Pushing tag `v1.1.0` ran the GitHub Actions deploy (run `48460411617`, 13m15s) and produced `v1.1.0 (r12)` (`deploy-a31a4713`, succeeded), so the tag path works with OpenRouter. Cloud memory extraction is not verified |
| GitHub Actions deploy (`.github/`) | Verified 2026-12-08 on a GitHub-hosted runner: a manual `workflow_dispatch` on `main` deployed `v1.0.1 (r9)`, and pushing tag `v1.0.2` triggered a run (`48212379666`) that checked the tag against `agent.yaml`, built, deployed (`deploy-e6c0d8cf`) and reported the deployment healthy. Earlier failures were a service account IP lock, a missing `If-None-Match` upload header, and Atlas not allowing the platform IPs |

## Repository layout

```
README.md                  this guide
AGENTS.md                  instructions for coding agents (CLAUDE.md is a symlink to it)
CONTRIBUTING.md, SECURITY.md, .editorconfig, .github/ (PR and issue templates, dependabot, workflow)
infra/                     Terraform: M10 cluster + scoped database user (+ optional IP access list)
atlas-agent/               agentengine project (project-config.yaml, memory settings)
  agents/atlas-agent/      the agent: Google ADK + Python, memory on
    src/agent_atlas_agent/ llm.py, tools.py, system_message.py, main.py
    tests/unit/            fast tests with fakes (no network, no Docker, no model)
    tests/e2e/             tests against the running local stack
    scripts/e2e.sh         run the e2e suite
    scripts/predeploy.sh   the full pre-deploy gate
    scripts/release.sh     gate, bump version, commit, confirm, deploy, tag
.github/workflows/deploy.yml        deploy from GitHub Actions on a release tag (not run)
.github/scripts/agentengine-deploy.sh   the pipeline logic (archive, build, deploy, verify)
```

Commands below use `$REPO_ROOT`, the root of your clone, so nothing depends on where you cloned it. Set it once in
**every terminal tab** (run this from anywhere inside the clone; before `git init`, set it to the clone path by hand):

```bash
export REPO_ROOT="$(git rev-parse --show-toplevel)"
```

The agent directory is `$REPO_ROOT/atlas-agent/agents/atlas-agent`. The scripts themselves work from any location.

## 1. Prerequisites

- macOS, Linux, or Windows via WSL
- Docker Desktop or Docker Engine with Compose v2 (Podman works on Linux with `podman-docker` and `podman-compose`).
  **Give Docker enough disk** (builds pull large Python layers; see [Troubleshooting](#troubleshooting)).
- Python 3.11 (the agent container runs 3.11; the test scripts pin it) and [`uv`](https://docs.astral.sh/uv/)
- Terraform 1.6 or later
- Network access to `agentengine.mongodb.com`, `github.com` and `release-assets.githubusercontent.com`
  (CLI download and template clone), `ghcr.io` (images), `docker.io`, `registry.terraform.io`, `cloud.mongodb.com`
- An Atlas project, and an Atlas **project API key with the Project Owner role** on it
- An LLM endpoint and key, and a [Voyage AI](https://www.voyageai.com/) key (memory embeddings)

## 2. Install the CLI

The download page requires SSO sign-in in a browser: <https://agentengine.mongodb.com/download-cli>.
It then shows the install command. Reviewing the script first is recommended:

```bash
curl -fsSL https://agentengine.mongodb.com/api/v1/cli/install.sh -o install.sh && less install.sh
bash install.sh                      # or: curl -fsSL https://agentengine.mongodb.com/api/v1/cli/install.sh | bash
export PATH="$HOME/.local/bin:$PATH"   # if the installer warns that ~/.local/bin is not on PATH
agentengine version
```

The installer downloads the binary from the gateway's release list, verifies its SHA-256, checks the
reported version, and installs to `~/.local/bin/agentengine`. Later upgrades: `agentengine self-update`.
Optional: `export AGENTENGINE_TELEMETRY_ENABLED=false`.

## 3. Authenticate

Run in your own terminal (it opens a browser and needs a free local port for the OIDC callback):

```bash
agentengine auth login
agentengine auth status        # expect: "Signed in as: <you>"; "Directory context: none found" until `init`
```

Token expired: `agentengine auth logout && agentengine auth login`. `--no-browser` prints the URL instead.

## 4. Provision Atlas with Terraform (`infra/`)

Creates a dedicated **M10** replica set (M10 is the smallest tier that supports the Atlas Search indexes
the memory server creates) and a database user for the agent. Provider `mongodb/mongodbatlas ~> 2.22`.

```bash
cd "$REPO_ROOT/infra"
cp .env.example .env                           # put MONGODB_ATLAS_PUBLIC_KEY / MONGODB_ATLAS_PRIVATE_KEY in .env
cp terraform.tfvars.example terraform.tfvars   # set project_id, cluster_name, database_names, optional ip_access_list
set -a && source .env && set +a                # REPEAT in every terminal tab; variables do not carry across tabs
terraform init
terraform validate && terraform plan
terraform apply                                # an M10 bills while it exists; first apply takes several minutes
```

Check the API key authenticates before applying (expect `200`):

```bash
curl -s -o /dev/null -w "%{http_code}\n" --digest -u "$MONGODB_ATLAS_PUBLIC_KEY:$MONGODB_ATLAS_PRIVATE_KEY" \
  -H "Accept: application/vnd.atlas.2023-02-01+json" https://cloud.mongodb.com/api/atlas/v2/groups/<project id>
```

Then wire the output into the agent. Do **not** print the URI into logs or chat; write it straight to the file:

```bash
terraform output -raw mongodb_uri     # sensitive; paste into MONGODB_URI in the agent's .env (next section)
```

**Optional: Atlas service account for `agentengine atlas` scripting.** The scripted `agentengine atlas profile|cluster|
database-user ...` commands need an Atlas **service account** (the Terraform API keys do not work). Set
`create_atlas_service_account = true` and `org_id = "<org id>"` in `terraform.tfvars` (the API key then needs org-level rights
to create service accounts, for example Organization Owner), run `terraform apply`, then export the credentials in the shell
that runs the CLI without printing them:

```bash
cd "$REPO_ROOT/infra"
export MONGODB_ATLAS_CLIENT_ID="$(terraform output -raw atlas_service_account_client_id)"
export MONGODB_ATLAS_CLIENT_SECRET="$(terraform output -raw atlas_service_account_client_secret)"
```

The secret lives in Terraform state and is returned only on creation; it expires after `atlas_service_account_secret_hours`
(default 720). **Not run yet.**

**Database user roles.** With memory enabled the agent needs more than its own database: the memory
server uses `mdb_memory_<id>` and `mdb_store_<id>`, where `<id>` is the agentengine project id (one value
locally, another once deployed). Atlas roles cannot match database names by prefix or regex, so the
choices are exact names (`database_names`) or the built-in any-database roles. This repo uses
`grant_any_database = true` (`readWriteAnyDatabase` + `dbAdminAnyDatabase`), which is verified working
but lets the user read and write **every database on the cluster**. Use a cluster dedicated to this agent.

Add your IP to the Atlas project access list (`ip_access_list = ["x.x.x.x/32"]` in `terraform.tfvars`, then
`terraform apply`, or in the Atlas UI). Without it the agent cannot reach the cluster.

## 5. The agent and running it locally

`atlas-agent/` was scaffolded with the command below (already done in this repo; use it to start a new agent).
The CLI reads keys from the **environment**: `LLM_API_KEY` (not `OPENAI_API_KEY`) and, with `--memory`,
`VOYAGE_API_KEY`. `--yes` fails if they are missing.

```bash
export LLM_API_KEY='<llm key>'  VOYAGE_API_KEY='<voyage key>'
cd "$REPO_ROOT"
agentengine create --template hello-world-agent-adk --memory --name "Atlas Agent" --dir ./atlas-agent \
  --llm openai-compatible --llm-base-url <openai-compatible base url, ending /v1> \
  --llm-auth-header api-key --llm-model gpt-4o-mini --smoke-test --yes
```

Template slugs: `hello-world-agent` (LangGraph Python), `hello-world-agent-ts`, `hello-world-agent-adk`,
`hello-world-agent-openai`, `insurance-agent`, `insurance-agent-ts`, `insurance-agent-adk`,
`insurance-agent-openai`, `chatbot-client`. For OpenAI itself use `--llm openai` instead of the
`openai-compatible` flags. For an OpenAI-compatible gateway, verify the key and header first:

```bash
curl -s -o /dev/null -w "%{http_code}\n" <base url>/chat/completions -H "api-key: $LLM_API_KEY" \
  -H "Content-Type: application/json" -d '{"model":"gpt-4o-mini","messages":[{"role":"user","content":"Hello"}]}'
```

The Grove gateway used here (Azure API Management) returned 200 for the `api-key` header and 401 for
`Authorization: Bearer` and `Ocp-Apim-Subscription-Key`. The model call itself is configured in
`atlas-agent/agents/atlas-agent/src/agent_atlas_agent/llm.py`.

Configure `atlas-agent/agents/atlas-agent/.env` (gitignored; `env.example` lists the names):

```
MONGODB_URI=<from terraform output>
VOYAGE_API_KEY=<voyage key>
LLM_PROVIDER=openrouter
OPENROUTER_API_KEY=<openrouter key>
OPENROUTER_MODEL=<openrouter model id, for example openrouter/free>
# Grove only (LLM_PROVIDER=grove):
# LLM_API_KEY=<llm key>
# OPENAI_BASE_URL=<llm gateway base url; treated as a secret>
```

If a `.env` value contains `&` (for example `MONGODB_URI`), quote it or do not `source` the file; use `grep`/`cut` to read single keys.

In `dev.yaml`, use the Atlas cluster instead of a local MongoDB container:

```yaml
services:
  mongodb:
    local: false
```

Start the stack (Docker must be running; the first run pulls images) and test it:

```bash
cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
agentengine dev up           # hot-reload; UI at http://localhost:3000; also: dev logs | restart | stop | down | clean
```
```bash
curl -X POST 'http://localhost:3000/api/v1/projects/<local project id>/workspaces/atlas-agent/invoke' \
  -H 'Content-Type: application/json' -d '{"message": "Hello", "user_id": "test-user"}'
```

`dev up` prints the exact URL and project id. **Always send `user_id`** when memory is on: without it the turn
fails with `runtime_lost`, and `docker logs atlas-agent-app-1` shows `durable Memory identity is incomplete`.

## 6. Test before deploying

Order of use: **unit tests** (seconds, run constantly) → **e2e on the hot-reload stack** while developing →
**the full gate in isolated mode before every deploy** (isolated mode mounts no source, so it is closest to the
cloud image).

```bash
cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
uv run --python 3.11 --group dev pytest tests/unit -v   # unit only; no stack needed
scripts/e2e.sh                                          # e2e against the running stack
scripts/predeploy.sh --isolated                         # ruff, pyright, agent validate, unit, e2e (isolated stack)
```

- Unit tests (`tests/unit/`) cover the tools and LLM wiring with fakes: no network, Docker, or real model.
- e2e tests (`tests/e2e/`) use the real model, memory server, and Atlas: plain invoke, date tool, memory
  save and recall, memory isolation between users, and rejection of a request with no `user_id`.
  Expect about 3 minutes. LLM output varies, so assertions are loose; each test uses a fresh random `user_id`.
- Scripts pin Python 3.11 (`uv run --python 3.11`). Without that, `uv` picks the newest host Python and can fail
  building `fastuuid` (a `litellm` dependency with no wheel for Python 3.15).

## 7. Release and deploy

Treat every cloud deploy as a **release**: gate it, bump the version, deploy, then tag the commit.
The platform does not keep your git history, so the git tag is what maps a deployed version back to code.

**One-time setup before the first deploy.** `.env` is **not** synced to the platform:
- Register the workspace without menus. `--org-id` and `--project-id` skip the interactive pickers (the picker hides ids;
  list them with `agentengine organization list --base-url https://agentengine.mongodb.com --json` and `agentengine project list --base-url https://agentengine.mongodb.com --org-id <org-id> --json`; outside an agent directory they need `--base-url`):
  ```bash
  cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
  agentengine init --org-id <org-id> --project-id <project-id>
  ```
- Set the secrets without prompts (nothing is echoed; memory extraction needs `VOYAGE_API_KEY` and the LLM key at project scope).
  Grove:
  ```bash
  cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
  grep -E '^(LLM_API_KEY|VOYAGE_API_KEY|MONGODB_URI|OPENAI_BASE_URL)=' .env | agentengine secret set --from-file - --on-empty error
  ```
  OpenRouter (`.env` is not synced, so the model and provider must be platform secrets too; extraction reads `OPENAI_API_KEY`):
  ```bash
  cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
  printf 'LLM_PROVIDER=openrouter\nOPENROUTER_MODEL=<model id>\n' | agentengine secret set --from-file - --on-empty error
  printf 'OPENAI_API_KEY=%s\n' "$(grep -E '^OPENROUTER_API_KEY=' .env | cut -d= -f2- | tr -d '\n')" | agentengine secret set --from-file - --on-empty error
  grep -E '^OPENROUTER_API_KEY=' .env | cut -d= -f2- | tr -d '\n' | agentengine secret set OPENROUTER_API_KEY --stdin
  ```
  `--from-file` cannot take a NAME; a single named secret uses `--stdin`. `--sync` can time out after 10 minutes (the values are still stored).
- Deploy's pre-check needs a valid `network.egress` policy in `agent.yaml`, and a linked Atlas cluster whose
  `MONGODB_URI` secret matches a live cluster (`agentengine atlas setup`; add `--yes` to accept the Atlas defaults and IP access-list changes without prompts). Add the deployed runtime's egress IPs to
  the Atlas access list.

**Release checklist (every deploy):**
1. Working tree clean and on the branch you intend to release.
2. `scripts/predeploy.sh --isolated` passes (ruff, pyright, validate, unit, isolated e2e).
3. Bump the version: `agentengine agent bump-version <patch|minor|major>` (edits `version:` in `agent.yaml`;
   with `version: auto` it edits `pyproject.toml`; also update `app_version` in `main.py`). Use patch for fixes and prompt tweaks, minor for new tools or
   behavior, major for breaking changes to callers.
4. Commit the bump (for example `Release v0.1.1`).
5. Deploy: `agentengine deploy --build` (or `agentengine build` then `agentengine deploy`). On an interactive terminal
   `deploy` may offer to run `init` and `atlas setup`; do those first (above) so it has nothing to ask. With redirected
   output, `--json`, or `--all` it never prompts and prints the missing setup commands instead.
6. Check the result: `agentengine deploy get -f`, then smoke-test the deployed agent with `agentengine invoke --user-id <id> "Hello"`.
7. Tag and push: `git tag -a v<version> -m "Release v<version>"` then `git push --follow-tags`.

`scripts/release.sh <patch|minor|major>` automates steps 1 to 5 and 7 locally (clean-tree check, gate, bump,
commit, a **confirmation prompt** before deploying, then the tag only after the deploy succeeds). It never pushes.
Run once on 2026-12-02 (see the verified table). Read it before using it.

```bash
cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
scripts/release.sh patch
```

**Timing (measured once, 2026-12-02):** the isolated gate takes about 5 minutes (e2e about 163 s plus stack start). The platform
Docker build itself is about 2.5 minutes: dependency install about 38 s (`Resolved 251 packages in 2ms`, from the archive's
`uv.lock`), then about 100 s copying and exporting large layers (the virtualenv and bundled Python). Total deploy wall time is
longer than the image build; the rest is outside the build log (executor start, rollout). Look at a build with
`agentengine build list` and `agentengine build logs <build id>`. Build labels ending in `-dirty` mean the archive held
uncommitted changes, so commit before releasing.

**Version facts:**
- Deployments report the declared version plus a revision, for example `v0.1.0 (r1)`.
- Builds are immutable images with ids (`bld_...`). `deploy` uses the last successful build.
- Go back to a known-good release: `agentengine deploy --build-id <id>` or `--version <version>`.
  The docs describe no dedicated rollback command, though deployments can end `rolled_back`.
- History and status: `agentengine deploy list|get|logs|cancel`, `agentengine build list|logs|cancel`.
- Promote without rebuilding: `agentengine build promote <build id> --workspace prod` (a build must have deployed
  successfully first, unless `--force` with the project owner role). Use separate workspaces per environment.
- Preview limits: 10 concurrent builds and 100 builds per rolling 24 hours per project.
- **One version, two places.** The version of record is **1.0.0**: `agent.yaml` has `version: 1.0.0` and
  `src/agent_atlas_agent/main.py` has `App(..., app_version="1.0.0")`. `agentengine agent bump-version` edits only
  `agent.yaml`, so `scripts/release.sh` also rewrites `app_version` in `main.py` and commits both. If you bump by hand,
  update `main.py` to match.

## 8. Deploy from GitHub Actions (CI/CD)

An alternative to deploying from your laptop with the CLI. It implements the platform's
[Build from Your Own CI/CD Pipeline](https://www.mongodb.com/docs/agentengine/deploy/ci-cd/) guide: the workflow archives the
agent directory, uploads it, builds it, deploys the build, and checks that **that** deployment is healthy. It authenticates
with a project-scoped **service account** (not your personal login). Verified once by a manual run on `main`; the identifiers below are placeholders for your own.

Files: `.github/workflows/deploy.yml` (trigger, permissions, approval gate), `.github/dependabot.yml` (action pin updates) and `.github/scripts/agentengine-deploy.sh`
(the logic; lint it and dry-run it locally). A release tag `v<x.y.z>` or a manual run on `main` triggers a deploy.

**One-time setup**

1. **Archive-source workspace.** The pipeline uploads an archive, so the workspace must be archive-source (a GitHub-connected
   workspace rejects it with `409 UNSUPPORTED_SOURCE_TYPE`). From the agent directory (this registers a new workspace and
   prints its id). `--org-id` and `--project-id` skip the menus; `--workspace-id <id>` instead re-links an existing workspace:
   ```bash
   cd "$REPO_ROOT/atlas-agent/agents/atlas-agent"
   agentengine init --org-id <org-id> --project-id <project-id>
   ```
2. **Service account** for the pipeline (the secret is shown **once**; rotate with `agentengine service-account rotate <client-id> --project-id <project-id>`):
   ```bash
   agentengine service-account create ci-pipeline --base-url https://agentengine.mongodb.com --project-id <project-id> --role PROJECT_OWNER \
     --description "CI pipeline" --secret-expires-in 720h
   ```
   **IP access list gotcha:** the account is created locked to the IP you created it from (`service-account get <client-id>
   --project-id <project-id> --json` shows `ip_access_list`). GitHub-hosted runners use other IPs, and every API call from the
   runner then fails with `401 INVALID_TOKEN`, even though the token exchange succeeds. There is no `service-account update`
   command, so lift the restriction in the Agent Engine UI (Project > Service accounts) or recreate the account with
   `--ip-access-list`. GitHub publishes about 5,600 IPv4 ranges (`https://api.github.com/meta`, key `actions`) that change often,
   so an allow-list is impractical; use a self-hosted runner with a fixed IP if you need a real restriction.
   Verify the account before storing it in GitHub. This exchanges the credentials for a token (curl prompts for the secret
   without echoing it) and makes one authenticated read of the project; a JSON project document means it works:
   ```bash
   CLIENT_ID='<client-id>'
   curl --fail-with-body --silent --show-error --user "$CLIENT_ID" --data grant_type=client_credentials \
     "${AGENTENGINE_API_BASE_URL:-https://agentengine.mongodb.com}/api/v1/oauth/token" | \
   jq -er '"Authorization: Bearer " + .access_token' | \
   curl --fail-with-body --silent --show-error --header @- \
     "${AGENTENGINE_API_BASE_URL:-https://agentengine.mongodb.com}/api/v1/projects/<project-id>"
   ```
   A paired Atlas service account is created along with a `PROJECT_OWNER` account (the CLI asks first; `--enable-atlas-pairing`
   answers for scripts). The secret is shown once, in the top-level `client_secret` field of the `--json` output (not `service_account.active_secret.masked_value`, which is a masked copy): rotate with `agentengine service-account rotate <client-id> --project-id <project-id>`; the old secret
   works for up to 7 days unless you rotate again. If a secret is ever pasted into chat or a ticket, rotate twice.
3. **Platform secrets and Atlas link** as in section 7 (the `secret set --from-file -` import and `atlas setup`). The
   pipeline does not read your `.env`.
4. **GitHub settings** (Settings > Secrets and variables > Actions). Variables are not secret; the client id and secret go in
   **repository secrets** (this repo's plan does not support required reviewers on a private repo, so there is no approval
   step: a `v*.*.*` tag push or a manual run on `main` deploys immediately). Where your plan supports environments, prefer a
   `production` environment with required reviewers and a tag/`main` restriction, and uncomment `environment: production` in the workflow:
   ```bash
   cd "$REPO_ROOT"
   gh variable set AGENTENGINE_PROJECT_ID   --body "<project-id>"
   gh variable set AGENTENGINE_WORKSPACE_ID --body "<workspace-id>"
   gh secret set AGENTENGINE_CLIENT_ID --body "<client-id>"
   printf %s "<client-secret>" | gh secret set AGENTENGINE_CLIENT_SECRET   # or omit stdin for a prompt
   ```

**Releasing**: pass the local gate, bump the version (`agentengine agent bump-version patch`, and keep `app_version` in
`main.py` equal), commit, then tag and push the tag. Approve the run in the Actions tab.

```bash
cd "$REPO_ROOT/atlas-agent/agents/atlas-agent" && scripts/predeploy.sh --isolated
```
```bash
cd "$REPO_ROOT" && git tag -a v<x.y.z> -m "Release v<x.y.z>" && git push --follow-tags
```

(`scripts/release.sh` deploys with the CLI instead; use one path or the other, not both.)

**What the script guards**: the tag must equal `version:` in `agent.yaml`, and `app_version` in the source must match; the
commit sha is recorded on the build; a duplicate build for the same commit is followed rather than failed; it fails on build
`failed`/`cancelled`, deployment `failed`/`rolled_back`/`cancelled`, or a timeout (build 30 min, deploy 15 min); and it waits for
the deployment **it started** to report healthy (not an older deployment still marked current).

**Dry run (no network, no credentials)** to check the version rules and see what would be archived:

```bash
cd "$REPO_ROOT" && DRY_RUN=1 AGENTENGINE_PROJECT_ID=x AGENTENGINE_WORKSPACE_ID=x \
  AGENT_DIR=atlas-agent/agents/atlas-agent COMMIT_SHA=local BRANCH=main .github/scripts/agentengine-deploy.sh
```

**Known gaps and assumptions**
- `actions/checkout` is pinned to a commit SHA and kept current by `.github/dependabot.yml` (it bumped it to v7.0.1 to clear the Node 20 deprecation warning).
- The CI/CD docs' upload example omits a header the presigned URL requires: the PUT must send `If-None-Match: *` (signed headers are `host;if-none-match`), or S3 returns `403 SignatureDoesNotMatch`.
- Deployment status: the CI/CD page shows `successful` but the CLI shows `succeeded`; the script accepts both. `failed`, `rolled_back` and `cancelled` are assumed terminal failures from the CLI docs.
- `uv.lock` is gitignored here. A CLI deploy still uploads it (it is in the archive), but a GitHub Actions checkout does not have it, so CI builds would re-resolve dependencies. Commit the lock file for reproducible CI builds.
- The CI/CD page says not to declare the platform's SDK packages in `pyproject.toml`; the generated template does list
  `agent-engine-runner-shared` and `agent-engine-sdk-adk`. Unverified whether that matters for archive builds.
- The archive includes `tests/` and `scripts/` (excludes `.venv`, `.env*`, `.git`, caches, `.agentengine`).

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Terraform `401 USER_UNAUTHORIZED` creating the cluster | API key role too low | Give the key **Project Owner** on the project |
| Terraform `No credentials set` / 401 | Keys not exported in this terminal tab | `set -a && source .env && set +a` in `infra/` |
| Terraform `Invalid index` on `connection_strings[0]` | Provider v2 returns an object | Use `connection_strings.standard_srv` |
| `dev up`: memory-server unhealthy; log `not authorized on mdb_memory_... listIndexes` | DB user lacks roles on memory databases | `grant_any_database = true` (or list the names), `terraform apply`, `dev down && dev up` |
| `dev up` times out connecting to Atlas | IP not on the project access list | Add your IP |
| Invoke returns `runtime_lost`; app log `durable Memory identity is incomplete` | Request had no `user_id` | Send `user_id` |
| `uv run` fails building `fastuuid` | Host Python 3.15 | Use `--python 3.11`; delete the agent's `.venv` and retry |
| `dev up --isolated`: `no space left on device` | Docker Desktop disk full | `docker system df`, `docker builder prune`, raise the disk size in Docker Desktop |
| `create`: `--llm-auth-header is required` | `openai-compatible` needs the header name | Pass `--llm-auth-header api-key` (or the gateway's header) |
| `create` / CLI: `x509: OSStatus -26276` | Local proxy or sandbox breaking TLS | Run in a normal terminal; the CLI still works |
| `auth login`: `bind: operation not permitted` | Sandbox blocks local ports | Run it in your own terminal |
| Installer: `curl (22) 403` | Network blocks `release-assets.githubusercontent.com` | Allow that host |
| Deploy: Orchestration Engine and Memory crash-loop (`0/2`, `0/1` ready); condition says the OE could not reach MongoDB via `MONGODB_URI`; deploy times out after 30 min | The Atlas project's IP access list is missing the platform's egress IPs (the CLI `atlas setup` link can report `linked` and `egress sync: ok` while they are absent) | `agentengine atlas setup-ip-access --json` (needs `MONGODB_ATLAS_CLIENT_ID`/`SECRET`, see section 4); it lists the IPs it added. Then redeploy: `agentengine deploy --build-id <last good build>` |
| Deploy fails in seconds with `internal TLS certificate provisioning ... CertificatesReady is not True ... platform infrastructure issue` | The project's shared environment was left unhealthy by earlier failed deployments | Fix the cause (row above), wait a few minutes, retry the deploy; if it persists, contact support with the project, workspace, tenant environment and deployment ids |
| Workflow: token exchange succeeds, then `archive-init` (and other API calls) return `401 INVALID_TOKEN`, while the same token works from your laptop | The service account's IP access list is locked to the IP it was created from | See the IP access list note in section 8: remove the restriction in the UI or recreate the account |
| `deploy --build` ends with `session expired; automatic re-login failed` while `Deploying…` | Network dropped or the laptop slept while the CLI followed the deploy; the deployment keeps running on the platform | `agentengine auth login --timeout 5m`, then `agentengine deploy get <deployment id>` (id is printed at start). Do not re-run `--build` until you have checked it |
| `deploy` fails in Deploy setup: `Atlas egress precondition failed: Atlas network access for this project is not ready yet` | Atlas project IP access / egress sync is still propagating after `atlas setup` (preview; first seen 2026-12-01, cause not confirmed) | Wait a few minutes and retry `agentengine deploy --build`. Check `agentengine atlas status`; if not synced, `agentengine atlas setup-ip-access --json` (expects `{"configured": true}`; needs `MONGODB_ATLAS_CLIENT_ID`/`MONGODB_ATLAS_CLIENT_SECRET`, see section 4), then retry. Still failing after about 15 min: contact MongoDB support |

## Cost and cleanup

An M10 bills while it exists, whether or not the agent runs. When you are done:

```bash
cd "$REPO_ROOT/infra" && set -a && source .env && set +a && terraform destroy
```

This deletes the cluster and its data. `agentengine dev stop` stops local containers; `dev clean` also removes local volumes.

## Security

- This project is licensed under the [Apache License 2.0](LICENSE).
- GitHub Actions needs no LLM secrets: the deployed agent reads its LLM settings from platform secrets, so only the Agent Engine service account secrets and project/workspace variables belong in GitHub. Do not add the OpenRouter key there.
- The LLM gateway URL (`OPENAI_BASE_URL`, Grove only) is treated as a secret: keep it out of source, logs and chat. Its hostname still appears in `agent.yaml` (egress policy) and `project-config.yaml` (memory extraction), which the platform needs as plain values.
- Never commit `.env` files, `terraform.tfvars`, or Terraform state (state holds the generated database password).
  They are in `.gitignore`. Use a remote backend with encryption for shared state.
- Pass keys through the environment or `.env`, never as command-line literals you save in docs or history.
- Rotate any key that was pasted into a chat, ticket, or shell history.
- `grant_any_database = true` is broad (see section 4). Prefer exact `database_names` if the cluster is shared.
