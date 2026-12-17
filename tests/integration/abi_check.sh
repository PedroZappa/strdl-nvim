#!/bin/sh
# Opt-in parser ABI check. NOT part of tests/run.sh or make test.
# It only inspects the local Neovim runtime and local query files.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
. "$repo/scripts/terminal-colors.sh"
NVIM=${NVIM:-nvim}

if [ "${STRDL_ABI_CHECK:-}" != "1" ]; then
  printf '%sSKIP%s: ABI check is disabled; set STRDL_ABI_CHECK=1 to run it\n' "$STRDL_YELLOW" "$STRDL_RESET"
  exit 0
fi

if ! command -v "$NVIM" >/dev/null 2>&1; then
  printf '%sSKIP%s: Neovim executable not found (%s)\n' "$STRDL_YELLOW" "$STRDL_RESET" "$NVIM"
  exit 0
fi

printf '%sINFO%s: local Tree-sitter ABI check\n' "$STRDL_CYAN" "$STRDL_RESET"
STRDL_ROOT="$repo" \
  "$NVIM" --headless -i NONE -u "$repo/tests/minimal_init.lua" \
  -l "$repo/tests/integration/abi_check.lua"
