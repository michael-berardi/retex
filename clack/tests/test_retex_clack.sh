#!/usr/bin/env bash
set -euo pipefail
# RETEX_REFERENCE: the program of the last release (required), which the new build is measured against.
[ -x "${RETEX_REFERENCE:-}" ] || { echo "set RETEX_REFERENCE to the program of the last release" >&2; exit 1; }
reference="$(cd "$(dirname "$RETEX_REFERENCE")" && pwd)/$(basename "$RETEX_REFERENCE")"
cd "$(dirname "$0")/../.."
export RETEX_NO_UPDATE_CHECK=1 CI=1
compiler="$HOME/.local/bin/clack"
mkdir -p clack/build
tmp=$(mktemp -d "$PWD/clack/build/verification.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
"$compiler" --version
"$compiler" build --release clack -o clack/build/retex
"$compiler" test clack
"$compiler" verify --strict clack
# Explicit temp paths for every command, including both benchmark implementations.
export HOME="$tmp/home" TMPDIR="$tmp"
mkdir "$HOME"
python3 -B clack/tests/integration.py "$tmp" "$PWD/clack/build/retex" "$reference"
