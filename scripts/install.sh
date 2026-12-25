#!/bin/sh
# Retex installer:
#   curl -fsSL https://github.com/michael-berardi/retex/releases/latest/download/install.sh | sh
# Finds the release archive for this machine in SHA256SUMS, checks its SHA-256 (and on macOS its Developer ID
# signature) before anything is installed, and links `retex` into ~/.local/bin. No sudo, no shell-profile
# edits; re-running upgrades in place and keeps the release it replaced.
#
# Layout: $RETEX_HOME/<version>/retex, $RETEX_HOME/current -> <version>, $RETEX_BIN_DIR/retex -> current/retex.
# Environment: RETEX_HOME (default ~/.local/share/retex), RETEX_BIN_DIR (default ~/.local/bin),
# RETEX_VERSION (default: latest, e.g. 1.12.11), RETEX_RELEASE_BASE (download base override, used by tests).
set -eu

REPO="https://github.com/michael-berardi/retex"
HOME_DIR="${RETEX_HOME:-$HOME/.local/share/retex}"
BIN_DIR="${RETEX_BIN_DIR:-$HOME/.local/bin}"
case "$HOME_DIR" in /*) ;; *) HOME_DIR="$(pwd)/$HOME_DIR" ;; esac
case "$BIN_DIR" in /*) ;; *) BIN_DIR="$(pwd)/$BIN_DIR" ;; esac
if [ -n "${RETEX_RELEASE_BASE:-}" ]; then BASE="$RETEX_RELEASE_BASE"
elif [ -n "${RETEX_VERSION:-}" ]; then BASE="$REPO/releases/download/v${RETEX_VERSION#v}"
else BASE="$REPO/releases/latest/download"; fi

say() { printf '%s\n' "$*"; }
die() { printf 'retex install: %s\n' "$*" >&2; exit 1; }

if command -v curl >/dev/null 2>&1; then fetch() { curl -fsSL --retry 3 -o "$2" "$1" || die "download failed: $1; nothing was installed"; }
elif command -v wget >/dev/null 2>&1; then fetch() { wget -q -O "$2" "$1" || die "download failed: $1; nothing was installed"; }
else die "needs curl or wget"; fi
command -v tar >/dev/null 2>&1 || die "needs tar"
if command -v sha256sum >/dev/null 2>&1; then sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else die "needs sha256sum or shasum"; fi

# make_tmp <name> [stage-path...]: the download folder. It and the stage paths are removed however the script ends.
make_tmp() {
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/$1-install.XXXXXX") || die "cannot create a temporary folder"
  STAGE1="${2:-$TMP}"; STAGE2="${3:-$TMP}"
  trap 'rm -rf "$TMP" "$STAGE1" "$STAGE2"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

# The platform part of the archive names: macos-arm64, linux-x86_64, ...
platform() {
  os=$(uname -s); arch=$(uname -m)
  case "$os" in
    Darwin) os=macos
      # A shell under Rosetta reports x86_64 on Apple silicon.
      if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then arch=arm64; fi ;;
    Linux) os=linux ;;
  esac
  case "$arch" in aarch64) arch=arm64 ;; amd64) arch=x86_64 ;; esac
  PLATFORM="$os-$arch"
}

# expect <file> <name>: the file's SHA-256 must equal the line for <name> in SHA256SUMS.
expect() {
  want=$(awk -v n="$2" '{ f=$2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }' "$TMP/SHA256SUMS")
  case "$want" in *[!0-9a-f]*) want="" ;; esac
  [ "${#want}" = 64 ] || die "no valid checksum for $2 in SHA256SUMS; nothing was installed"
  got=$(sha256 "$1")
  [ "$got" = "$want" ] || die "checksum mismatch for $2; nothing was installed (expected $want, got $got)"
}

# get_archive <name>: find <name>-<version>-<platform>.tar.gz in SHA256SUMS, download, check and unpack it in $TMP/x.
get_archive() {
  platform
  say "Downloading $1 for $PLATFORM..."
  fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"
  ASSET=$(awk -v p="$1-" -v s="-$PLATFORM.tar.gz" '
    { f=$2; sub(/^\*/, "", f); n=length(f)-length(p)-length(s)
      if (n > 0 && index(f, p) == 1 && substr(f, length(p)+n+1) == s) {
        v=substr(f, length(p)+1, n)
        if (v ~ /^[0-9]+\.[0-9]+\.[0-9]+$/) { print f; exit } } }' "$TMP/SHA256SUMS")
  if [ -z "$ASSET" ]; then
    has=$(awk '{ f=$2; sub(/^\*/, "", f); if (f ~ /\.(tar\.gz|zip)$/) printf "%s%s", (c++ ? ", " : ""), f }' "$TMP/SHA256SUMS")
    die "this release has no build for $PLATFORM (SHA256SUMS lists: ${has:-no archive}); build from source: $REPO. Nothing was installed"
  fi
  VERSION=${ASSET#"$1-"}; VERSION=${VERSION%"-$PLATFORM.tar.gz"}
  # Stay on this version even if a newer release appears between the two downloads.
  case "$BASE" in */releases/latest/download) BASE="$REPO/releases/download/v$VERSION" ;; esac
  fetch "$BASE/$ASSET" "$TMP/$ASSET"
  expect "$TMP/$ASSET" "$ASSET"
  mkdir "$TMP/x"
  tar -xzf "$TMP/$ASSET" -C "$TMP/x" || die "cannot unpack $ASSET; nothing was installed"
}

# tool_copy <file> <command>: true when nothing is there, or a plain copy of the tool itself (`<command> <version>`).
tool_copy() {
  if [ ! -e "$1" ] && [ ! -L "$1" ]; then return 0; fi
  if [ -L "$1" ] || [ ! -f "$1" ] || [ ! -x "$1" ]; then return 1; fi
  case "$("$1" --version 2>/dev/null </dev/null || true)" in "$2 "[0-9]*.[0-9]*.[0-9]*) return 0 ;; esac
  return 1
}

path_hint() {
  case ":${PATH:-}:" in *":$BIN_DIR:"*) ;; *) say "Add $BIN_DIR to your PATH:  export PATH=\"$BIN_DIR:\$PATH\"" ;; esac
}

# swap_link <target> <link>: rename a fresh link over the old one.
swap_link() {
  rm -f "$2.tmp.$$"
  ln -s "$1" "$2.tmp.$$" || die "cannot create a link in $(dirname "$2")"
  if mv -fT "$2.tmp.$$" "$2" 2>/dev/null || mv -fh "$2.tmp.$$" "$2" 2>/dev/null; then return 0; fi
  if rm -f "$2" && mv "$2.tmp.$$" "$2"; then return 0; fi
  rm -f "$2.tmp.$$"; die "cannot update the link $2"
}

# own_link <file>: a link this installer made.
own_link() {
  [ -L "$1" ] || return 1
  case "$(readlink "$1")" in "$HOME_DIR"/*) return 0 ;; esac
  return 1
}

main() {
  CMD="$BIN_DIR/retex"
  STAGE="$HOME_DIR/.stage.$$"
  make_tmp retex "$STAGE"
  get_archive retex

  BIN="$TMP/x/retex"
  [ -f "$BIN" ] || die "$ASSET has no retex binary inside; nothing was installed"
  chmod 755 "$BIN"
  if [ "$os" = macos ] && command -v codesign >/dev/null 2>&1; then
    codesign --verify --strict \
      -R '=identifier "retex" and anchor apple generic and certificate leaf[subject.OU] = "T63VT9UAY2"' \
      "$BIN" >/dev/null 2>&1 || die "the macOS binary is not a Developer ID signed Retex build; nothing was installed"
  fi
  got=$("$BIN" --version 2>&1 </dev/null) || die "the downloaded binary does not run on this machine: $got; nothing was installed"
  [ "$got" = "retex $VERSION" ] || die "the downloaded binary reports '$got', not retex $VERSION; nothing was installed"

  # Refuse before changing anything that is not ours.
  REL="$HOME_DIR/$VERSION"
  MARK=".retex-installed"
  if [ -e "$REL" ] && [ ! -f "$REL/$MARK" ]; then die "$REL was not made by this installer; nothing was installed. Move it away or set RETEX_HOME"; fi
  if [ -e "$HOME_DIR/current" ] && ! own_link "$HOME_DIR/current"; then die "$HOME_DIR/current was not made by this installer; nothing was installed"; fi
  own_link "$CMD" || tool_copy "$CMD" retex ||
    die "$CMD is not a copy of Retex, so it was left alone and nothing was installed; move it away or set RETEX_BIN_DIR"

  mkdir -p "$HOME_DIR" "$BIN_DIR" || die "cannot create $HOME_DIR or $BIN_DIR"
  chmod 700 "$HOME_DIR" 2>/dev/null || true
  PREV=$(readlink "$HOME_DIR/current" 2>/dev/null || true)
  mkdir "$STAGE"
  cp "$BIN" "$STAGE/retex" || die "cannot write to $HOME_DIR"
  printf 'installed by retex install.sh\nversion=%s\nhome=%s\n' "$VERSION" "$HOME_DIR" > "$STAGE/$MARK"
  # Same version again: replace the binary with one rename.
  if [ -d "$REL" ]; then mv -f "$STAGE/retex" "$REL/retex"; else mv "$STAGE" "$REL"; fi || die "cannot write $REL"
  swap_link "$REL" "$HOME_DIR/current"
  swap_link "$HOME_DIR/current/retex" "$CMD"

  got=$("$CMD" --version 2>&1 </dev/null) || die "the installed command does not run: $got"
  # Keep this release and the one it replaced; remove older folders this installer made.
  for old in "$HOME_DIR"/[0-9]*; do
    [ -f "$old/$MARK" ] || continue
    case "$old" in "$REL"|"$PREV") ;; *) rm -rf "$old" ;; esac
  done
  say "$got installed ($CMD)."
  path_hint
  say "Run this installer again to update."
}

main "$@"
