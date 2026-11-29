#!/bin/sh
# Opt-in real telescope.nvim smoke check. NOT part of tests/run.sh or make test.
# No install, network access, or telemetry is performed.
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
NVIM=${NVIM:-nvim}

if [ "${STRDL_REAL_TELESCOPE:-}" != "1" ]; then
  printf 'SKIP: real Telescope smoke is disabled; set STRDL_REAL_TELESCOPE=1 to run it\n'
  exit 0
fi

if ! command -v "$NVIM" >/dev/null 2>&1; then
  printf 'SKIP: Neovim executable not found (%s)\n' "$NVIM"
  exit 0
fi

printf 'INFO: real telescope.nvim extension smoke\n'
STRDL_ROOT="$repo" \
  "$NVIM" --headless -i NONE -u "$repo/tests/minimal_init.lua" \
  -l "$repo/tests/integration/real_telescope.lua"
