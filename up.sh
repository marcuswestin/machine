#!/usr/bin/env bash
set -euo pipefail

# Required macOS major for this setup; minor and patch releases are allowed.
# Keep this here so the single-file bootstrap can check before installing Nix.
readonly TARGET_MACOS_MAJOR=27

REPO_URL="${MACHINE_REPO_URL:-https://github.com/marcuswestin/machine.git}"
REPO_DIR="${MACHINE_REPO_DIR:-$HOME/code/machine}"
REPO_REF="${MACHINE_REPO_REF:-main}"
MACHINE_HOST="${MACHINE_HOST:-machine}"
NIX_INSTALL_URL="${NIX_INSTALL_URL:-https://install.determinate.systems/nix}"

info() {
  printf '==> %s\n' "$*"
}

check_macos() {
  local platform version
  platform="$(uname -s)"
  if [ "$platform" != Darwin ]; then
    printf 'This setup requires macOS %s; detected %s.\n' "$TARGET_MACOS_MAJOR" "$platform" >&2
    return 1
  fi

  version="$(sw_vers -productVersion)"
  if [ "${version%%.*}" = "$TARGET_MACOS_MAJOR" ]; then
    return
  fi

  if [ "${MACHINE_ALLOW_UNSUPPORTED_MACOS:-}" = 1 ]; then
    printf 'Warning: overriding macOS requirement (target %s, detected %s). Package requirements still apply.\n' \
      "$TARGET_MACOS_MAJOR" "$version" >&2
    return
  fi

  printf 'This setup targets macOS %s; detected macOS %s. Stopping before setup changes.\n' \
    "$TARGET_MACOS_MAJOR" "$version" >&2
  printf 'Upgrade macOS, or explicitly override for this invocation with MACHINE_ALLOW_UNSUPPORTED_MACOS=1.\n' >&2
  return 1
}

load_nix() {
  if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
    # shellcheck disable=SC1091
    . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  fi

  if [ -e "$HOME/.nix-profile/etc/profile.d/nix.sh" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.nix-profile/etc/profile.d/nix.sh"
  fi
}

nix_cmd() {
  nix --extra-experimental-features 'nix-command flakes' "$@"
}

start_sudo_keepalive() {
  if [ "${MACHINE_SUDO_KEEPALIVE_ACTIVE:-}" = 1 ]; then
    return
  fi

  export MACHINE_SUDO_KEEPALIVE_ACTIVE=1

  # Prompt once up front. Later privileged commands still need to invoke `sudo`
  # explicitly; this only keeps the timestamp warm while setup runs.
  printf 'Authorize setup with Touch ID or your Mac password.\n'
  sudo -v

  # Refresh the sudo timestamp without prompting. If the timestamp is revoked or
  # expires unexpectedly, the next sudo command will ask normally.
  while true; do
    sudo -n -v 2>/dev/null || exit
    sleep 30
  done &
  sudo_keepalive_pid="$!"

  cleanup_sudo_keepalive() {
    kill "$sudo_keepalive_pid" 2>/dev/null || true
    sudo -k
  }
  trap cleanup_sudo_keepalive EXIT
}

install_nix() {
  if command -v nix >/dev/null 2>&1; then
    info "Nix already installed"
    return
  fi

  info "Installing Nix with Determinate Nix Installer"
  curl --proto '=https' --tlsv1.2 -sSf -L "$NIX_INSTALL_URL" | sh -s -- install --determinate --no-confirm
  load_nix
}

git_cmd() {
  nix_cmd shell --quiet nixpkgs#git -c git "$@"
}

update_repo() (
  # This script can run before the checkout contains scripts/step.sh.
  if [[ "${MACHINE_PROGRESS:-1}" == 1 && -t 1 && "${TERM:-}" != dumb ]]; then
    SECONDS=0
    elapsed() { printf '\r> %02d:%02d' "$((SECONDS / 60))" "$((SECONDS % 60))"; }
    elapsed
    while sleep 1; do elapsed; done &
    timer=$!
    finish_update() {
      local status=$?
      kill "$timer" 2>/dev/null || true
      wait "$timer" 2>/dev/null || true
      elapsed
      if (( status == 0 )); then printf '\n'; else printf '  failed (%d)\n' "$status"; fi
    }
    trap finish_update EXIT
  fi
  # pull fetches the branch itself. Avoid a second network round trip.
  git_cmd -C "$REPO_DIR" checkout --quiet "$REPO_REF"
  git_cmd -C "$REPO_DIR" pull --quiet --ff-only origin "$REPO_REF"
)

clone_repo() {
  if [ -d "$REPO_DIR/.git" ]; then
    info "Updating repo to latest $REPO_REF"
    update_repo
    return
  fi

  if [ -e "$REPO_DIR" ]; then
    printf 'Refusing to clone into existing non-git path: %s\n' "$REPO_DIR" >&2
    exit 1
  fi

  info "Cloning machine repo into $REPO_DIR"
  mkdir -p "$(dirname "$REPO_DIR")"
  git_cmd clone --branch "$REPO_REF" "$REPO_URL" "$REPO_DIR"
}

setup_machine() {
  info "Running repo machine setup"
  cd "$REPO_DIR"
  MACHINE_HOST="$MACHINE_HOST" MACHINE_BOOTSTRAP=1 bash scripts/up-local.sh
}

main() {
  check_macos
  # Read-only entrypoint shared by local setup and just recipes.
  if [ "${1:-}" = --check-os ]; then
    return
  fi

  printf 'Update the checkout, install missing tools and apply settings without restarting apps? [y/N] '
  if ! IFS= read -r answer || [[ "$answer" != [yY] && "$answer" != [yY][eE][sS] ]]; then
    printf 'Setup cancelled.\n'
    return
  fi
  start_sudo_keepalive
  printf '\n'
  load_nix
  install_nix
  clone_repo
  setup_machine
}

main "$@"
