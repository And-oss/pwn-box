#!/usr/bin/env bash

set -Eeuo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PREFIX=${PWN_INSTALL_PREFIX:-"$HOME/.local"}
BIN_DIR=$PREFIX/bin
SHARE_DIR=$PREFIX/share/pwn-box
CONFIG_DIR=${PWN_CONFIG_DIR:-"$HOME/.config/pwn-box"}

info() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }

[[ $(uname -s) == Darwin ]] || info "Non-macOS host detected; the CLI will use the default Docker context."
command -v docker >/dev/null 2>&1 || die "Docker is required"
if [[ $(uname -s) == Darwin ]]; then
    command -v colima >/dev/null 2>&1 || die "Colima is required: brew install colima qemu"
fi

mkdir -p "$BIN_DIR" "$SHARE_DIR" "$CONFIG_DIR"
install -m 755 "$ROOT/pwn" "$BIN_DIR/pwn"
install -m 644 "$ROOT/Dockerfile" "$SHARE_DIR/Dockerfile"
install -m 644 "$ROOT/docker-compose.yml" "$SHARE_DIR/docker-compose.yml"
if [[ ! -f $CONFIG_DIR/tools.conf ]]; then
    install -m 644 "$ROOT/config/tools.conf" "$CONFIG_DIR/tools.conf"
    info "Created $CONFIG_DIR/tools.conf"
else
    info "Kept existing $CONFIG_DIR/tools.conf"
fi

info "Installed pwn to $BIN_DIR/pwn"
case :$PATH: in
    *:"$BIN_DIR":*) ;;
    *) printf '\nAdd this to your shell configuration:\n  export PATH="%s:$PATH"\n' "$BIN_DIR" ;;
esac
printf '\nRun: pwn --help\n'
