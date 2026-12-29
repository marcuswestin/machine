#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

printf 'Collecting app usage dates and recent launch activity. Only the system log query uses sudo.\n'
if sudo -v; then
  bun scripts/app-activity.ts --sudo-log
else
  printf 'Continuing with user-level activity sources.\n'
  bun scripts/app-activity.ts
fi

just discover global > /dev/null
printf 'Local reports are in inventory-global/discovery/. Run just b-review or use the machine-sync skill in Codex.\n'
