#!/usr/bin/env bash
set -euo pipefail

MACHINE_HOST="${MACHINE_HOST:-machine}"

info() {
  printf '====> %s\n' "$*"
}

nix_cmd() {
  nix --extra-experimental-features 'nix-command flakes' "$@"
}

main() {
  local scripts_dir
  scripts_dir="$(dirname "${BASH_SOURCE[0]}")"
  bash "$scripts_dir/../up.sh" --check-os
  if [[ "${MACHINE_BOOTSTRAP:-}" != 1 ]]; then
    source "$scripts_dir/settings-prompt.sh"
    local result=0
    confirm_prompt "Use the current checkout." "Install missing tools and apply settings without restarting apps?" || result=$?
    if (( result == 2 )); then
      printf 'Setup cancelled.\n'
      return
    fi
    (( result == 0 )) || return 1
    # Direct invocations need one sudo session spanning both passes too.
    export MACHINE_BOOTSTRAP=1
    exec "$scripts_dir/with-sudo-keepalive.sh" bash "${BASH_SOURCE[0]}"
  fi
  export MACHINE_HOST
  export MACHINE_PROGRESS="${MACHINE_PROGRESS:-1}"
  # Pass 1 installs the declared toolchain. Its pre-switch Codex preflight and
  # restart plan already need bun, taplo, and chezmoi, so borrow them from nixpkgs.
  info "Install tools and apply settings without restarting apps"
  nix_cmd shell --quiet nixpkgs#just nixpkgs#bun nixpkgs#taplo nixpkgs#chezmoi -c just partial-apply-to-machine
  # Pass 2 uses the installed tools for guided setup, removals and verification.
  info "Full sync, Omi Bench, and removal review"
  # Only this invocation can reuse the successful partial pass.
  MACHINE_CLT_CHECKED=1 MACHINE_SYSTEM_APPLIED=1 nix_cmd shell --quiet nixpkgs#just -c just c-sync
}

main "$@"
