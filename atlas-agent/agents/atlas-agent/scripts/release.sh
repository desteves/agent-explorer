#!/usr/bin/env bash
# Release flow: gate -> bump version -> commit -> (confirm) deploy -> tag.
#   scripts/release.sh <patch|minor|major>
# Nothing is pushed. The tag is created only after a successful deploy.
set -euo pipefail

BUMP="${1:-}"
case "$BUMP" in patch|minor|major) ;; *) echo "usage: $0 <patch|minor|major>" >&2; exit 2 ;; esac

AGENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$AGENT_DIR"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree is not clean. Commit or stash your changes first." >&2
  exit 1
fi

echo "==> Pre-deploy gate (isolated)"
"$AGENT_DIR/scripts/predeploy.sh" --isolated

echo "==> Bump version ($BUMP)"
agentengine agent bump-version "$BUMP"
VERSION="$(awk '/^version:/ {print $2; exit}' agent.yaml)"
# Keep main.py's app_version in step with agent.yaml (bump-version only edits agent.yaml).
perl -pi -e "s/app_version=\"[^\"]*\"/app_version=\"${VERSION}\"/" src/agent_atlas_agent/main.py
git add agent.yaml src/agent_atlas_agent/main.py
git commit -m "Release v${VERSION}"

read -r -p "Deploy v${VERSION} to the cloud now? This changes the live agent. [y/N] " ANSWER
if [[ "$ANSWER" != "y" && "$ANSWER" != "Y" ]]; then
  echo "Not deployed. Version commit v${VERSION} is local. Deploy later: agentengine deploy --build"
  exit 0
fi

agentengine deploy --build
git tag -a "v${VERSION}" -m "Release v${VERSION}"
echo "Deployed and tagged v${VERSION}. Push when ready: git push --follow-tags"
