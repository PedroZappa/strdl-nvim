#!/bin/sh
# Opt-in Neovim 0.13 vim.ui.img contract check. Not part of make test/verify.
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
nvim_bin=${NVIM:-nvim}

if [ "${STRDL_REAL_NATIVE_IMG:-}" != "1" ]; then
  printf 'SKIP: real native image check disabled; set STRDL_REAL_NATIVE_IMG=1 to run it\n'
  exit 0
fi
if ! command -v "$nvim_bin" >/dev/null 2>&1; then
  printf 'SKIP: Neovim executable not found (%s)\n' "$nvim_bin"
  exit 0
fi

"$nvim_bin" --headless --noplugin -u NONE -i NONE \
  -c "luafile $repo/tests/integration/real_native_img.lua" -c 'qa!'
