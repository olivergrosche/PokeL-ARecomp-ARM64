#!/usr/bin/env bash
# Dittobyte shows the first five bullets under "What's new" on the game overview.
set -euo pipefail
cd "$(dirname "$0")/../.."
version=${1:-$(bash tools/ceus/version.sh)}
entry=$(awk -v tag="v$version" '
  /^\[All releases\]/ { exit }
  /^## / {
    if (found) exit
    found = ($2 == tag || index($2, "[" tag "](") == 1)
    next
  }
  found && !started && /^[[:space:]]*$/ { next }
  found { started = 1; print }
' CHANGELOG.md)
if [[ $entry != "- "?* ]]; then
  echo "Expected a CHANGELOG.md section for v$version starting with a bullet list." >&2
  exit 1
fi
printf "## What's new\n\n%s\n\n" "$entry"
cat .github/RELEASE_NOTES.md
