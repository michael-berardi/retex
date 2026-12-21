#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export RETEX_NO_UPDATE_CHECK=1 CI=1
compiler="$HOME/.local/bin/clack"
# The Swift 1.10.0 binary the native port is compared with.
reference="${RETEX_REFERENCE:-$HOME/.cache/agent-scratch/backups/retex-swift-1.10.0}"
[ -x "$reference" ] || { echo "set RETEX_REFERENCE to a Retex 1.10.0 binary; none at $reference" >&2; exit 1; }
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
