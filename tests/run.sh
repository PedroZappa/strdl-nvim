#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export STRDL_ROOT="$repo"
NVIM=${NVIM:-nvim}
NODE=${NODE:-node}
if [ -n "${STRDL_TEST_DIR:-}" ]; then
  set -- "$STRDL_TEST_DIR"
else
  set -- "$repo/tests/unit" "$repo/tests/visual" "$repo/tests/picker"
fi

if [ -n "${NO_COLOR:-}" ] || [ -n "${STRDL_NO_COLOR:-}" ]; then
  RED=''
  GRN=''
  YEL=''
  BLU=''
  CYA=''
  BOLD=''
  RESET=''
else
  ESC=$(printf '\033')
  RED="${ESC}[31m"
  GRN="${ESC}[32m"
  YEL="${ESC}[33m"
  BLU="${ESC}[34m"
  CYA="${ESC}[36m"
  BOLD="${ESC}[1m"
  RESET="${ESC}[0m"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/strdl-tests.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

spec_passed=0
spec_failed=0
total_passed=0
total_failed=0
: > "$tmp/failures"

printf '%s%s%s\n' "$BLU" 'strdl.nvim headless tests' "$RESET"

for spec_dir in "$@"; do
  for spec in "$spec_dir"/*_spec.lua; do
    [ -f "$spec" ] || continue
    name=${spec##*/}
    printf '\n%s▶ %s%s\n' "$BLU" "$name" "$RESET"

    spec_status=ok
    if "$NVIM" --headless --noplugin -u NONE -l "$spec" > "$tmp/spec.out" 2>&1; then
      spec_passed=$((spec_passed + 1))
    else
      spec_failed=$((spec_failed + 1))
      spec_status=failed
    fi

    cat "$tmp/spec.out"

    result=$(grep '^STRDL_TEST_RESULT ' "$tmp/spec.out" | tail -n 1 || true)
    passed=$(printf '%s\n' "$result" | sed -n 's/.*passed=\([0-9][0-9]*\).*/\1/p')
    failed=$(printf '%s\n' "$result" | sed -n 's/.*failed=\([0-9][0-9]*\).*/\1/p')
    [ -n "$passed" ] || passed=0
    [ -n "$failed" ] || failed=0
    total_passed=$((total_passed + passed))
    total_failed=$((total_failed + failed))

    if [ "$spec_status" = "ok" ]; then
      printf '%s  ✓ spec passed%s\n' "$GRN" "$RESET"
    else
      printf '%s  ✗ spec failed%s\n' "$RED" "$RESET"
    fi

    grep '^STRDL_TEST_FAIL ' "$tmp/spec.out" >> "$tmp/failures" || true
  done
done

printf '\n%s▶ helper tests (Node)%s\n' "$BLU" "$RESET"

helper_status=ok
if "$NODE" "$repo/tests/helper/run.mjs" > "$tmp/helper.out" 2>&1; then
  spec_passed=$((spec_passed + 1))
else
  spec_failed=$((spec_failed + 1))
  helper_status=failed
fi

cat "$tmp/helper.out"

result=$(grep '^STRDL_TEST_RESULT ' "$tmp/helper.out" | tail -n 1 || true)
passed=$(printf '%s\n' "$result" | sed -n 's/.*passed=\([0-9][0-9]*\).*/\1/p')
failed=$(printf '%s\n' "$result" | sed -n 's/.*failed=\([0-9][0-9]*\).*/\1/p')
[ -n "$passed" ] || passed=0
[ -n "$failed" ] || failed=0
total_passed=$((total_passed + passed))
total_failed=$((total_failed + failed))

if [ "$helper_status" = "ok" ]; then
  printf '%s  ✓ spec passed%s\n' "$GRN" "$RESET"
else
  printf '%s  ✗ spec failed%s\n' "$RED" "$RESET"
fi

grep '^STRDL_TEST_FAIL ' "$tmp/helper.out" >> "$tmp/failures" || true

spec_total=$((spec_passed + spec_failed))
check_total=$((total_passed + total_failed))

printf '\n%s%s%s\n' "$BOLD" 'Test summary' "$RESET"
if [ "$spec_failed" -eq 0 ] && [ "$total_failed" -eq 0 ]; then
  printf '  %s%d passed%s, %d failed, %d total checks (%d/%d specs)\n' \
    "$GRN" "$total_passed" "$RESET" "$total_failed" "$check_total" "$spec_passed" "$spec_total"
else
  printf '  %s%d passed%s, %s%d failed%s, %d total checks (%d/%d specs)\n' \
    "$GRN" "$total_passed" "$RESET" "$RED" "$total_failed" "$RESET" "$check_total" \
    "$spec_passed" "$spec_total"
  printf '\n%s%s%s\n' "$RED" 'Failure details' "$RESET"
  if [ -s "$tmp/failures" ]; then
    while IFS= read -r line; do
      printf '  %s%s%s\n' "$RED" "$line" "$RESET"
    done < "$tmp/failures"
  else
    printf '  A spec failed without a structured failure line; see its output above.\n'
  fi
fi

if [ "$spec_failed" -gt 0 ] || [ "$total_failed" -gt 0 ]; then
  exit 1
fi
