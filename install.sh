#!/usr/bin/env bash
# Installs the `pwn` fish function and sets PWN_DIR to this repo.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

say()  { printf "\033[1;32m==>\033[0m %s\n" "$*"; }
warn() { printf "\033[1;33m!!!\033[0m %s\n" "$*"; }
die()  { printf "\033[1;31mERR\033[0m %s\n" "$*" >&2; exit 1; }

command -v docker >/dev/null   || die "docker not found. Install Docker first."
docker compose version >/dev/null 2>&1 || die "docker compose plugin not found."

if [[ "$(uname -s)" == "Darwin" ]]; then
    command -v colima >/dev/null || warn "colima not found — recommended on macOS. brew install colima qemu"
fi

# --- fish function ----------------------------------------------------------
if command -v fish >/dev/null; then
    FISH_FUNC_DIR="$HOME/.config/fish/functions"
    mkdir -p "$FISH_FUNC_DIR"
    cp "$SCRIPT_DIR/pwn.fish" "$FISH_FUNC_DIR/pwn.fish"
    say "Installed $FISH_FUNC_DIR/pwn.fish"

    fish -c "set -Ux PWN_DIR '$SCRIPT_DIR'"
    say "Set PWN_DIR = $SCRIPT_DIR (fish universal)"
else
    warn "fish shell not found — skipping fish install."
fi

# --- bash/zsh hint ----------------------------------------------------------
if [[ "${SHELL:-}" == *bash* || "${SHELL:-}" == *zsh* ]]; then
    echo
    say "For bash/zsh, add this to your ~/.bashrc or ~/.zshrc:"
    echo
    echo "    export PWN_DIR='$SCRIPT_DIR'"
    echo "    source '$SCRIPT_DIR/pwn.bash'"
fi

echo
say "Done. Run:  pwn"
