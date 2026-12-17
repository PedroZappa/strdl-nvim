#!/bin/sh
# Opt-in Neovim 0.13 vim.ui.img check. Not part of make test/verify.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
. "$repo/scripts/terminal-colors.sh"
nvim_bin=${NVIM:-nvim}

if [ "${STRDL_REAL_NATIVE_IMG:-}" != "1" ]; then
  printf '%sSKIP%s: real native image check disabled; set STRDL_REAL_NATIVE_IMG=1 to run it\n' "$STRDL_YELLOW" "$STRDL_RESET"
  exit 0
fi
if ! command -v "$nvim_bin" >/dev/null 2>&1; then
  printf '%sSKIP%s: Neovim executable not found (%s)\n' "$STRDL_YELLOW" "$STRDL_RESET" "$nvim_bin"
  exit 0
fi

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/strdl-native-img.XXXXXX")
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM
output="$tmpdir/result.txt"
png="$tmpdir/tiny.png"

printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=' > "$tmpdir/tiny.b64"
# BSD base64 uses -D, GNU uses -d.
if printf '' | base64 -d >/dev/null 2>&1; then
  base64 -d < "$tmpdir/tiny.b64" > "$png"
else
  base64 -D < "$tmpdir/tiny.b64" > "$png"
fi

# vim.ui.img._supported requires a real stdout_tty UI, so this check must run
# in the terminal (not --headless). It opens Neovim briefly and exits.
STRDL_ROOT="$repo" \
STRDL_NATIVE_IMG_PNG="$png" \
STRDL_NATIVE_IMG_OUT="$output" \
  "$nvim_bin" --noplugin -u NONE -i NONE \
    -c "luafile $repo/tests/integration/real_native_img.lua" -c 'qa!' >/dev/null 2>&1 || true
[ -f "$output" ] && strdl_color_report < "$output"
