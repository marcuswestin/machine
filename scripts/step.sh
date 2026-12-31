#!/usr/bin/env bash
set -euo pipefail

# Only wrap non-interactive work. Prompts need the real terminal and must
# never compete with the timer for the current line.
report=false
if [[ "$1" == --report ]]; then
  report=true
  shift
fi
label="$1"
shift
if [[ "${MACHINE_PROGRESS:-0}" != 1 || ! -t 1 || "${TERM:-}" == dumb ]]; then
  exec "$@"
fi

log="$(mktemp -t machine-step)"
printf '%s: %s\n' "$(date +%H:%M:%S)" "$label"
SECONDS=0
duration() {
  printf '\r%s%02d:%02d' "${1:-  }" "$((SECONDS / 60))" "$((SECONDS % 60))"
}
duration
while sleep 1; do duration; done &
timer=$!

finish() {
  local status=$?
  kill "$timer" 2>/dev/null || true
  wait "$timer" 2>/dev/null || true
  duration '> '
  if (( status == 0 )); then
    printf '  done\n'
    if $report; then cat "$log"; fi
    rm -f "$log"
  else
    printf '  failed (%d)\n' "$status" >&2
    tail -n 20 "$log" >&2
    printf 'Full output: %s\n' "$log" >&2
  fi
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
"$@" >"$log" 2>&1
