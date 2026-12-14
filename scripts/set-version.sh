#!/usr/bin/env bash
# Sets the release version everywhere it lives: the plugin manifests (Claude Code and Codex) and every skill's
# metadata.version. Usage: scripts/set-version.sh 1.2.0
set -euo pipefail

version="${1:-}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 <major.minor.patch>" >&2
  exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

for manifest in plugins/*/.claude-plugin/plugin.json plugins/*/.codex-plugin/plugin.json; do
  [ -f "$manifest" ] || continue
  tmp="$(mktemp)"
  sed -E "s/^(  \"version\": )\"[^\"]*\"/\1\"${version}\"/" "$manifest" > "$tmp"
  mv "$tmp" "$manifest"
  echo "updated $manifest"
done

for file in plugins/*/skills/*/SKILL.md; do
  tmp="$(mktemp)"
  awk -v v="$version" '
    NR == 1 { print; next }
    !done && /^---$/ { done = 1 }
    !done && /^  version:/ { print "  version: \"" v "\""; next }
    { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
  echo "updated $file"
done

if ! grep -q "^## \[${version}\]" CHANGELOG.md; then
  echo "note: add a '## [${version}]' section to CHANGELOG.md" >&2
fi
