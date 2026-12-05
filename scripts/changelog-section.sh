#!/usr/bin/env bash
# =============================================================================
#  Title        : Changelog section extractor
#  File         : scripts/changelog-section.sh
#  Description  : Prints the CHANGELOG.md section for a given version
#  Author       : Sergio Farfan <sergio.farfan@gmail.com>
#  Version      : 1.3.3
#  Created      : 2026-06-30
#  Updated      : 2026-12-04
#  License      : MIT (see LICENSE)
#  Repository   : https://github.com/sergio-farfan/alttab-macos
#  Runtime      : Bash
# =============================================================================
set -euo pipefail

# Print the CHANGELOG.md section body for a given version (Keep a Changelog
# format: headings like "## [1.1.1] - 2026-06-17"). Exits 1 if not found.
# Usage: scripts/changelog-section.sh <version>    e.g. 1.1.1

VERSION="${1:?usage: scripts/changelog-section.sh <version>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHANGELOG="$ROOT/CHANGELOG.md"

section="$(awk -v ver="$VERSION" '
  $0 ~ ("^## \\[" ver "\\]") { grab=1; next }
  grab && /^## \[/ { exit }
  grab { print }
' "$CHANGELOG")"

if [ -z "$(printf '%s' "$section" | tr -d '[:space:]')" ]; then
  echo "No CHANGELOG section for version $VERSION" >&2
  exit 1
fi

printf '%s\n' "$section"
