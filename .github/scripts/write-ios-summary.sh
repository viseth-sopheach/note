#!/usr/bin/env bash
set -euo pipefail
repo="$(printf '%s' "$REPOSITORY" | tr '[:upper:]' '[:lower:]')"
owner="${repo%%/*}"
name="${repo#*/}"
printf '## Viseth Ad Hoc IPA\n\nInstall page: https://%s.github.io/%s/\n' "$owner" "$name" >> "$GITHUB_STEP_SUMMARY"
