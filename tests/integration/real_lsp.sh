#!/bin/sh
# Opt-in published-v1 LSP smoke check. NOT part of tests/run.sh or make test.
# No install, network access, or telemetry is performed.
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
NVIM=${NVIM:-nvim}
LSP=${STRDL_LSP_BIN:-strudel-lsp-server}

if [ "${STRDL_REAL_LSP:-}" != "1" ]; then
  printf 'SKIP: real LSP smoke is disabled; set STRDL_REAL_LSP=1 to run it\n'
  exit 0
fi

if ! command -v "$NVIM" >/dev/null 2>&1; then
  printf 'SKIP: Neovim executable not found (%s)\n' "$NVIM"
  exit 0
fi
if ! command -v "$LSP" >/dev/null 2>&1; then
  printf 'SKIP: published LSP server not found (%s)\n' "$LSP"
  exit 0
fi

printf 'INFO: real strudel-lsp-server smoke (%s)\n' "$LSP"
STRDL_ROOT="$repo" STRDL_LSP_BIN="$LSP" \
  "$NVIM" --headless -i NONE -u "$repo/tests/minimal_init.lua" \
  -l "$repo/tests/integration/real_lsp.lua"
