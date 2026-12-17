/**
 * Download and verify the pinned ShellCheck binary used by `make shell-check`.
 *
 * This installer has no npm dependency: it fetches one official release
 * archive with curl, checks its SHA-256 against the digest published on the
 * release asset, extracts only the `shellcheck` binary into the gitignored
 * `runtime-helper/.tools/`, and verifies the binary's version. Linting then
 * runs that cached binary directly, so `make shell-check` performs no download
 * and needs no system-wide ShellCheck.
 *
 * @module strdl-helper/install-shellcheck
 */

import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { chmodSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const RELEASE = 'v0.12.0';
const VERSION = '0.12.0';
const HERE = dirname(fileURLToPath(import.meta.url));
const TOOLS = join(HERE, '.tools');
const BINARY = join(TOOLS, 'shellcheck');

/**
 * Pinned release assets with the SHA-256 digests from the release API.
 * Windows has no pinned asset: it is best-effort and fails explicitly.
 */
const ASSETS = new Map([
  ['linux:x64', ['shellcheck-v0.12.0.linux.x86_64.tar.xz', '28827970d4166f58329182a0593f506ea54b40e34f18414ff43392baff9dc754']],
  ['linux:arm64', ['shellcheck-v0.12.0.linux.aarch64.tar.xz', 'ce1d8583a588c1065afc6808ee2d80746d463228323281e625300b3c5df35491']],
  ['darwin:x64', ['shellcheck-v0.12.0.darwin.x86_64.tar.xz', '31b90f7479ff233e612e5a30b8120bd16194bc7453e9dfdbec40328ad791850a']],
  ['darwin:arm64', ['shellcheck-v0.12.0.darwin.aarch64.tar.xz', '4ea9ce683eb2a3350fb87940161b0c2c15e5d98dff3f410860401c9c9664c11a']],
]);

/**
 * Resolve the pinned release asset and digest for the current platform.
 *
 * @returns {{asset: string, digest: string}} Asset name and expected SHA-256.
 * @throws {Error} When this platform has no pinned asset.
 */
function pinnedAsset() {
  const key = `${process.platform}:${process.arch}`;
  const pinned = ASSETS.get(key);
  if (!pinned) {
    throw new Error(`No pinned ShellCheck asset for ${key}; use a supported platform or a system binary.`);
  }
  return { asset: pinned[0], digest: pinned[1] };
}

/**
 * Run a command and return its standard output.
 *
 * @param {string} command - Executable to run.
 * @param {string[]} args - Arguments passed to the executable.
 * @returns {string} Captured standard output.
 * @throws {Error} When the command cannot start or exits nonzero.
 * @private
 */
function run(command, args) {
  const result = spawnSync(command, args, { encoding: 'utf8' });
  if (result.error || result.status !== 0) {
    throw new Error(`${command} failed: ${result.stderr || result.error?.message || 'no output'}`);
  }
  return result.stdout;
}

/**
 * Check a downloaded archive against its pinned SHA-256 digest.
 *
 * @param {string} path - Path of the downloaded archive.
 * @param {string} expected - Expected hexadecimal digest.
 * @returns {void} Nothing; throws on mismatch.
 * @throws {Error} When the archive digest does not match the pin.
 * @private
 */
function assertDigest(path, expected) {
  const actual = createHash('sha256').update(readFileSync(path)).digest('hex');
  if (actual !== expected) {
    throw new Error(`ShellCheck archive digest mismatch: expected ${expected}, got ${actual}`);
  }
}

/**
 * Verify the cached binary reports the pinned release version.
 *
 * @returns {void} Nothing; throws when the binary is missing or mismatched.
 * @throws {Error} When the binary cannot report the expected version.
 * @private
 */
function assertVersion() {
  const result = spawnSync(BINARY, ['--version'], { encoding: 'utf8' });
  const detail = result.stderr || result.error?.message || result.stdout || 'no output';
  if (result.error || result.status !== 0 || !result.stdout.includes(`version: ${VERSION}`)) {
    throw new Error(`Cached ShellCheck did not report version ${VERSION}: ${detail}`);
  }
}

mkdirSync(TOOLS, { recursive: true });
const { asset, digest } = pinnedAsset();
const archive = join(tmpdir(), `strdl-shellcheck-${process.pid}.tar.xz`);
const url = `https://github.com/koalaman/shellcheck/releases/download/${RELEASE}/${asset}`;
try {
  run('curl', ['-fsSL', '--max-time', '60', '-o', archive, url]);
  assertDigest(archive, digest);
  run('tar', ['-xf', archive, '-C', TOOLS, '--strip-components=1', `shellcheck-${RELEASE}/shellcheck`]);
  chmodSync(BINARY, 0o755);
  assertVersion();
  console.log(`[shellcheck] pinned binary ready at ${BINARY}`);
} finally {
  rmSync(archive, { force: true });
}
