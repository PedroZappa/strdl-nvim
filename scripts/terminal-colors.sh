#!/bin/sh
# Shared ANSI colour helpers for human-facing shell scripts.
#
# Sourced, never executed directly. Mirrors scripts/wizard-colors.mjs: colour is
# on only when stdout is a TTY or FORCE_COLOR is set, and NO_COLOR or
# STRDL_NO_COLOR always turn it off. The variables are exported so child Node
# and Neovim processes can label their own output with the same decision.
#
# Do not colour machine-readable output: generated files, paths captured by
# command substitution, and JSONL verdicts stay plain.

if [ -n "${NO_COLOR:-}" ] || [ -n "${STRDL_NO_COLOR:-}" ]; then
  STRDL_COLOR_ENABLED=0
elif [ -n "${FORCE_COLOR:-}" ] && [ "$FORCE_COLOR" != '0' ]; then
  STRDL_COLOR_ENABLED=1
elif [ -t 1 ]; then
  STRDL_COLOR_ENABLED=1
else
  STRDL_COLOR_ENABLED=0
fi

if [ "$STRDL_COLOR_ENABLED" -eq 1 ]; then
  _strdl_esc=$(printf '\033')
  STRDL_BOLD="${_strdl_esc}[1m"
  STRDL_DIM="${_strdl_esc}[2m"
  STRDL_RED="${_strdl_esc}[31m"
  STRDL_GREEN="${_strdl_esc}[32m"
  STRDL_YELLOW="${_strdl_esc}[33m"
  STRDL_BLUE="${_strdl_esc}[34m"
  STRDL_CYAN="${_strdl_esc}[36m"
  STRDL_RESET="${_strdl_esc}[0m"
else
  STRDL_BOLD=
  STRDL_DIM=
  STRDL_RED=
  STRDL_GREEN=
  STRDL_YELLOW=
  STRDL_BLUE=
  STRDL_CYAN=
  STRDL_RESET=
fi
unset _strdl_esc

export STRDL_COLOR_ENABLED STRDL_BOLD STRDL_DIM STRDL_RED STRDL_GREEN
export STRDL_YELLOW STRDL_BLUE STRDL_CYAN STRDL_RESET

# Colour the PASS/FAIL/SKIP/INFO label of each stdin line and leave the rest of
# the line untouched. Reads stdin, writes stdout; used by opt-in checks whose
# Lua or Node helper emits plain result lines.
strdl_color_report() {
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      PASS:*) printf '%sPASS%s%s\n' "$STRDL_GREEN" "$STRDL_RESET" "${line#PASS}" ;;
      FAIL:*) printf '%sFAIL%s%s\n' "$STRDL_RED" "$STRDL_RESET" "${line#FAIL}" ;;
      SKIP:*) printf '%sSKIP%s%s\n' "$STRDL_YELLOW" "$STRDL_RESET" "${line#SKIP}" ;;
      INFO:*) printf '%sINFO%s%s\n' "$STRDL_CYAN" "$STRDL_RESET" "${line#INFO}" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done
}
