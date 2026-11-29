#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export STRDL_ROOT="$repo"

for spec in "$repo"/tests/unit/*_spec.lua; do
  nvim --headless --noplugin -u NONE -l "$spec"
done
