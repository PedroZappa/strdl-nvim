#!/bin/sh
# Opt-in parser ABI check. NOT part of tests/run.sh or make test.
# It only inspects the local Neovim runtime and local query files.
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
NVIM=${NVIM:-nvim}

if [ "${STRDL_ABI_CHECK:-}" != "1" ]; then
  printf 'SKIP: ABI check is disabled; set STRDL_ABI_CHECK=1 to run it\n'
  exit 0
fi

if ! command -v "$NVIM" >/dev/null 2>&1; then
  printf 'SKIP: Neovim executable not found (%s)\n' "$NVIM"
  exit 0
fi

printf 'INFO: local Tree-sitter ABI check\n'
STRDL_ROOT="$repo" \
  "$NVIM" --headless -i NONE -u "$repo/tests/minimal_init.lua" \
  -l "$repo/tests/integration/abi_check.lua"
