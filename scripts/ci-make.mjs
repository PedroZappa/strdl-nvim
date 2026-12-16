#!/usr/bin/env node
/**
 * Cross-platform entry point for Makefile targets that need colour disabled.
 *
 * CI used to inline `NO_COLOR=1 make verify`, which PowerShell parses as a
 * command name. This wrapper sets the variable in Node's environment and spawns
 * `make` directly, so the same command works in PowerShell, cmd.exe and POSIX
 * shells. It installs nothing and does not mutate the checkout.
 *
 * Usage: node scripts/ci-make.mjs <target> [make args...]
 *
 * @module scripts.ci-make
 */

import { spawnSync } from 'node:child_process';

/**
 * Run a Makefile target with `NO_COLOR=1` and exit with its status.
 *
 * Inherits stdio so make output stays in the CI log verbatim. A missing or
 * failing `make` exits 1 with a diagnostic instead of silently succeeding.
 *
 * @param {string[]} args - Target and arguments forwarded to `make`.
 * @returns {never} Terminates the process with the child's exit status.
 */
function runMake(args) {
  const result = spawnSync('make', args, {
    stdio: 'inherit',
    env: { ...process.env, NO_COLOR: '1' },
  });

  if (result.error) {
    console.error(`[ci-make] could not run make: ${result.error.message}`);
    process.exit(1);
  }

  process.exit(result.status ?? 1);
}

if (process.argv.length < 3) {
  console.error('[ci-make] usage: node scripts/ci-make.mjs <target> [make args...]');
  process.exit(1);
}

runMake(process.argv.slice(2));
