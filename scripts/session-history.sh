#!/bin/sh
# Resolve shared command-line history for controlled test sessions.
# Sourced by the dev, visual and sidebar launchers so all three recall Ex
# commands typed in earlier sessions. Sourcing only sets shell variables;
# callers decide when to create the state directory and how to report it.

# Ex commands are the only history worth keeping in the isolated sessions:
# registers, search patterns, input-line history, marks, globals, buffer lists
# and hlsearch state stay out of the shada file. The required "'0" field keeps
# the parser happy while disabling edited-file marks and jump/changelists.
# Consumed by the three launchers that source this file; unused here by design.
# shellcheck disable=SC2034
SESSION_SHADA_OPTS="'0,<0,/0,@0,f0,:100,s10"

if [ "${STRDL_SESSION_SHADA:-}" = NONE ]; then
  session_shada=NONE
elif [ -n "${STRDL_SESSION_SHADA:-}" ]; then
  session_shada=$STRDL_SESSION_SHADA
else
  session_shada=${XDG_STATE_HOME:-$HOME/.local/state}/strdl-nvim/wizard-shada
fi

# Ensure the containing directory exists before Neovim writes its shada file.
prepare_session_history() {
  if [ "$session_shada" != NONE ]; then
    mkdir -p "$(dirname "$session_shada")"
  fi
}
