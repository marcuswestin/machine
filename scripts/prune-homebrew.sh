#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
  printf 'usage: %s diff|apply|selected host\n' "$0" >&2
  exit 64
fi

mode="$1"
host="$2"
nix_flags=(--extra-experimental-features 'nix-command flakes')

case "$mode" in
  diff | apply | selected) ;;
  *)
    printf 'unknown mode: %s\n' "$mode" >&2
    exit 64
    ;;
esac

brewfile="$(mktemp)"
desired_casks="$(mktemp)"
desired_formulae="$(mktemp)"
trap 'rm -f "$brewfile" "$desired_casks" "$desired_formulae"' EXIT

nix "${nix_flags[@]}" --option warn-dirty false eval --raw ".#darwinConfigurations.${host}.config.homebrew.brewfile" > "$brewfile"

ignored_packages() {
  jq -r --arg prefix "homebrew.$1." '.ignore[] | select(startswith($prefix)) | ltrimstr($prefix)' config/desktop-apps.json
}

awk -F'"' '/^cask "/ { print $2 }' "$brewfile" | sort -fu > "$desired_casks"
desired_cask_aliases="$(
  { cat "$desired_casks"; ignored_packages cask; } \
    | awk '{ print; sub(/^.*\//, ""); print }' \
    | sort -fu
)"
# A renamed cask may still be listed under its old token. Compare the
# installed Caskroom directories, so a symlink cannot trigger an uninstall.
caskroom="$(brew --prefix)/Caskroom"
canonical_casks() {
  while IFS= read -r token; do
    [[ -n "$token" ]] || continue
    if [[ -L "$caskroom/$token" ]]; then
      basename "$(realpath "$caskroom/$token")"
    else
      printf '%s\n' "$token"
    fi
  done
}
installed_casks="$(brew list --cask | canonical_casks | sort -fu)"
desired_cask_aliases="$(printf '%s\n' "$desired_cask_aliases" | canonical_casks | sort -fu)"
extra_casks="$(comm -23 <(printf '%s\n' "$installed_casks") <(printf '%s\n' "$desired_cask_aliases"))"

{ awk -F'"' '/^brew "/ { print $2 }' "$brewfile"; ignored_packages formula; } | sort -fu > "$desired_formulae"
installed_formulae="$(
  brew leaves --installed-on-request 2>/dev/null || brew leaves
)"
# Bundle matches a formula to the Cellar rack by its short name. A receipt
# can retain the old tap after a move, such as cirruslabs/cli/tart.
extra_formulae="$(
  printf '%s\n' "$installed_formulae" | sort -fu | awk -F/ '
    FILENAME == ARGV[1] { keep[$NF] = 1; next }
    NF && !($NF in keep)
  ' "$desired_formulae" -
)"

if [ "$mode" = diff ]; then
  if [ -n "$extra_casks" ]; then
    while IFS= read -r cask; do
      printf '[DIFF] homebrew.cask.%s: current=installed -> repo=absent (prune candidate)\n' "$cask"
    done <<< "$extra_casks"
  fi

  if [ -n "$extra_formulae" ]; then
    while IFS= read -r formula; do
      printf '[DIFF] homebrew.formula.%s: current=installed -> repo=absent (prune candidate)\n' "$formula"
    done <<< "$extra_formulae"
  fi

  exit 0
fi

selected() {
  [[ "$mode" == apply ]] || jq -e --arg key "$1" '.remove | index($key) != null' config/desktop-apps.json >/dev/null
}

if [ -n "$extra_casks" ]; then
  while IFS= read -r cask; do
    selected "homebrew.cask.$cask" || continue
    # Avoid Homebrew's JSON cask API here; cask metadata bugs can break uninstall lookup.
    HOMEBREW_NO_AUTOREMOVE=1 HOMEBREW_NO_INSTALL_FROM_API=1 brew uninstall --cask --force "$cask"
  done <<< "$extra_casks"
fi

if [ -n "$extra_formulae" ]; then
  while IFS= read -r formula; do
    selected "homebrew.formula.$formula" || continue
    HOMEBREW_NO_AUTOREMOVE=1 brew uninstall --force "$formula"
  done <<< "$extra_formulae"
fi
