#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export STRDL_ROOT="$repo"
NVIM=${NVIM:-nvim}
NODE=${NODE:-node}
run_helper=1

# STRDL_HELPER_TESTS is an internal filter for the observability and io layers,
# and a public filter for direct `node tests/helper/run.mjs` calls. An ambient
# value must never narrow a full `tests/run.sh` run: that would report a green
# gate while skipping most helper suites. The layers below set it explicitly.
unset STRDL_HELPER_TESTS

if [ -n "${STRDL_TEST_DIR:-}" ]; then
  set -- "$STRDL_TEST_DIR"
else
  case "${1:-all}" in
    all)
      set -- "$repo/tests/unit" "$repo/tests/visual" "$repo/tests/visualization" \
        "$repo/tests/picker" "$repo/tests/workspace" "$repo/tests/io" \
        "$repo/tests/ux" "$repo/tests/session"
      ;;
    unit)
      set -- "$repo/tests/unit"
      run_helper=0
      ;;
    lsp)
      set -- "$repo/tests/unit/lsp_spec.lua"
      run_helper=0
      ;;
    runtime)
      set -- "$repo/tests/unit/runtime_spec.lua"
      run_helper=1
      ;;
    visual)
      set -- "$repo/tests/visual"
      run_helper=0
      ;;
    visualization)
      set -- "$repo/tests/visualization"
      run_helper=0
      ;;
    picker)
      set -- "$repo/tests/picker"
      run_helper=0
      ;;
    observability)
      set -- "$repo/tests/unit/observability_spec.lua"
      run_helper=1
      STRDL_HELPER_TESTS=metrics
      export STRDL_HELPER_TESTS
      ;;
    workspace)
      set -- "$repo/tests/workspace"
      run_helper=0
      ;;
    io)
      set -- "$repo/tests/io"
      run_helper=1
      STRDL_HELPER_TESTS=io
      export STRDL_HELPER_TESTS
      ;;
    ux)
      set -- "$repo/tests/ux"
      run_helper=0
      ;;
    session)
      set -- "$repo/tests/session"
      run_helper=0
      ;;
    integration)
      printf 'SKIP: integration layer is opt-in; run tests/integration/*.sh directly\n'
      exit 0
      ;;
    *)
      # Explicit spec files or directories.
      ;;
  esac
fi

for spec_path in "$@"; do
  if [ ! -e "$spec_path" ]; then
    printf 'ERROR: test path not found: %s\n' "$spec_path" >&2
    exit 1
  fi
  if [ -f "$spec_path" ]; then
    case "$spec_path" in
      *_spec.lua) ;;
      *)
        printf 'ERROR: explicit test file must end in _spec.lua: %s\n' "$spec_path" >&2
        exit 1
        ;;
    esac
  fi
done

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

# Deterministic gate: do not inherit the developer's user config or data dir.
export XDG_CONFIG_HOME="$tmp/config"
export XDG_DATA_HOME="$tmp/data"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"

spec_passed=0
spec_failed=0
specs_found=0
total_passed=0
total_failed=0
: > "$tmp/failures"

printf '%s%s%s\n' "$BLU" 'strdl.nvim headless tests' "$RESET"

run_spec() {
  spec=$1
  name=${spec##*/}
  printf '\n%s▶ %s%s\n' "$BLU" "$name" "$RESET"

  spec_status=ok
  if "$NVIM" --headless --noplugin -u NONE -i NONE -l "$spec" > "$tmp/spec.out" 2>&1; then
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
}

for spec_dir in "$@"; do
  if [ -f "$spec_dir" ]; then
    specs_found=$((specs_found + 1))
    run_spec "$spec_dir"
    continue
  fi
  for spec in "$spec_dir"/*_spec.lua; do
    [ -f "$spec" ] || continue
    specs_found=$((specs_found + 1))
    run_spec "$spec"
  done
done

if [ "$specs_found" -eq 0 ]; then
  printf 'ERROR: no *_spec.lua files found in requested paths\n' >&2
  exit 1
fi

if [ "$run_helper" -eq 1 ]; then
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
fi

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
