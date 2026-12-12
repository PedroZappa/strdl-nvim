#!/bin/sh
# Print the path of an already-installed nvim-web-devicons plugin for opt-in
# dev/wizard sessions. Never installs, downloads, or modifies anything.
set -eu

data_home=${XDG_DATA_HOME:-"${HOME:-}/.local/share"}

# Explicit override wins; a bad override fails soft so wizards stay usable.
if [ -n "${STRDL_DEVICONS_PATH:-}" ]; then
  if [ -d "$STRDL_DEVICONS_PATH/lua/nvim-web-devicons" ]; then
    printf '%s\n' "$STRDL_DEVICONS_PATH"
  fi
  exit 0
fi

for candidate in \
  "$data_home"/nvim/lazy/nvim-web-devicons \
  "$data_home"/nvim/site/pack/*/*/nvim-web-devicons \
  "${HOME:-}/.config/nvim/lazy/nvim-web-devicons"; do
  if [ -d "$candidate/lua/nvim-web-devicons" ]; then
    printf '%s\n' "$candidate"
    exit 0
  fi
done
exit 0
