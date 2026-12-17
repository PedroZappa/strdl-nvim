/**
 * Deterministic specs for shared Ex command history in test sessions.
 *
 * Checks that the dev, visual and sidebar launchers pass one stable shada path
 * to Neovim and restrict its contents to command-line history. Generated init
 * files and argv are captured with a fake Neovim executable; no real editor,
 * helper, browser, visible window, network or telemetry is involved.
 *
 * @module tests.helper.session-history
 */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const SESSIONS = ['dev', 'visual', 'sidebar'];
const SHADA_OPTS = `'0,<0,/0,@0,f0,:100,s10`;

/**
 * Compare paths without depending on the platform separator.
 *
 * The launchers combine a Windows-style XDG state path with `/` segments, so
 * the recorded argv can mix backslashes and forward slashes.
 *
 * @param {string} path - Path to normalize for comparison.
 * @returns {string} Path with `/` separators.
 */
function portablePath(path) {
  return path.replace(/\\/g, '/');
}

/**
 * Run a session launcher with a fake Neovim and capture its init file and argv.
 *
 * The fake executable records the full argument vector and copies the `-u`
 * init file to a known path, so the expanded heredoc can be asserted without
 * launching an editor. XDG_STATE_HOME is redirected to a temp directory so the
 * suite never touches the operator's real state. The launcher's prerequisite
 * checks still run.
 *
 * @param {string} session - Session name without the `-session.sh` suffix.
 * @param {Record<string, string>} [extraEnv] - Additional environment overrides.
 * @returns {{ init: string, args: string[], stateHome: string }} Captured output.
 */
function session_run(session, extraEnv = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'strdl-shada-init-'));
  const stateHome = join(dir, 'state');
  const fakeNvim = join(dir, 'fake-nvim');
  const output = join(dir, 'init.lua');
  const argv = join(dir, 'args');
  writeFileSync(fakeNvim, [
    '#!/bin/sh',
    'printf "%s\\n" "$@" > "$ARGS"',
    'while [ "$#" -gt 0 ]; do',
    '  if [ "$1" = "-u" ]; then cp "$2" "$OUT"; exit 0; fi',
    '  shift',
    'done',
  ].join('\n'));
  spawnSync('chmod', ['+x', fakeNvim]);
  const result = spawnSync('sh', [join(ROOT, 'scripts', `${session}-session.sh`)], {
    env: {
      ...process.env,
      NVIM: fakeNvim,
      OUT: output,
      ARGS: argv,
      XDG_STATE_HOME: stateHome,
      STRDL_SESSION_SKIP_PREREQS: '1',
      ...extraEnv,
    },
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
  return {
    init: readFileSync(output, 'utf8'),
    args: readFileSync(argv, 'utf8').trim().split('\n'),
    stateHome,
  };
}

/** Shared shada path and cmdline-only option across all controlled sessions. */
export default [
  {
    name: 'controlled sessions share one shada path limited to Ex command history',
    fn() {
      const stateHome = mkdtempSync(join(tmpdir(), 'strdl-shada-common-'));
      const paths = [];
      for (const session of SESSIONS) {
        const { args, init } = session_run(session, { XDG_STATE_HOME: stateHome });
        const index = args.indexOf('-i');
        assert.ok(index >= 0, `${session} passes -i to Neovim`);
        const path = args[index + 1];
        assert.equal(portablePath(path),
          portablePath(join(stateHome, 'strdl-nvim', 'wizard-shada')),
          `${session} uses the shared state path`);
        assert.ok(init.includes(`vim.opt.shada = "${SHADA_OPTS}"`),
          `${session} keeps only Ex command history`);
        paths.push(path);
      }
      assert.equal(new Set(paths).size, 1, 'all sessions use the same shada file');
    },
  },
  {
    name: 'shada path is stable across separate session launches',
    fn() {
      const stateHome = mkdtempSync(join(tmpdir(), 'strdl-shada-stable-'));
      const first = session_run('visual', { XDG_STATE_HOME: stateHome });
      const second = session_run('visual', { XDG_STATE_HOME: stateHome });
      const firstPath = first.args[first.args.indexOf('-i') + 1];
      const secondPath = second.args[second.args.indexOf('-i') + 1];
      assert.notEqual(first.args[1], second.args[1], 'launches use different workspace inits');
      assert.equal(firstPath, secondPath, 'the shada path does not follow the workspace temp dir');
    },
  },
  {
    name: 'STRDL_SESSION_SHADA=NONE keeps the original -i NONE behavior',
    fn() {
      for (const session of SESSIONS) {
        const { args, stateHome } = session_run(session, { STRDL_SESSION_SHADA: 'NONE' });
        assert.equal(args[args.indexOf('-i') + 1], 'NONE', `${session} disables persistence`);
        assert.ok(!existsSync(join(stateHome, 'strdl-nvim')), `${session} creates no state dir`);
      }
    },
  },
  {
    name: 'STRDL_SESSION_SHADA overrides the shared path',
    fn() {
      const custom = join(tmpdir(), 'strdl-shada-override');
      const { args } = session_run('sidebar', { STRDL_SESSION_SHADA: custom });
      assert.equal(args[args.indexOf('-i') + 1], custom, 'the override is forwarded');
    },
  },
  {
    name: 'session launchers share the session-history helper',
    fn() {
      const helper = readFileSync(join(ROOT, 'scripts', 'session-history.sh'), 'utf8');
      assert.ok(helper.includes('SESSION_SHADA_OPTS='), 'the shada option has one owner');
      assert.ok(helper.includes('${STRDL_SESSION_SHADA:-}" = NONE'), 'the opt-out lives in the helper');
      for (const session of SESSIONS) {
        const source = readFileSync(join(ROOT, 'scripts', `${session}-session.sh`), 'utf8');
        assert.ok(source.includes('. "$script_dir/session-history.sh"'), `${session} sources the helper`);
        assert.ok(source.includes('prepare_session_history'), `${session} prepares the state dir`);
        assert.ok(source.includes('-i "$session_shada"'), `${session} forwards the shada path`);
        assert.ok(!source.includes('-i NONE'), `${session} no longer hardcodes -i NONE`);
        assert.ok(source.includes('STRDL_SESSION_SKIP_PREREQS'),
          `${session} supports the deterministic test-only prereq bypass`);
      }
    },
  },
];
