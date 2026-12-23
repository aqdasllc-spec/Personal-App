#!/usr/bin/env bash
# Prints what's new in one version (docs/RELEASE_NOTES.md); fails when there is no text for it.
set -euo pipefail
notes=$(awk -v v="## $1" '$0==v{on=1;next} /^## /{on=0} on' "$(dirname "$0")/../docs/RELEASE_NOTES.md" | sed '/./,$!d')
[ -n "$notes" ] || { echo "::error::docs/RELEASE_NOTES.md has no text under '## $1'" >&2; exit 1; }
printf '%s\n' "$notes"
