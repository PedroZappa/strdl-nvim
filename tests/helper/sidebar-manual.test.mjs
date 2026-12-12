import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { CASES, REPO_ROOT, render_case_buffer } from '../../scripts/sidebar-manual.mjs';

export default [
  {
    name: 'sidebar checklist case buffer contains that case commands',
    fn() {
      const testCase = CASES[0];
      const text = render_case_buffer(testCase);
      assert.ok(text.includes(`CASE ${testCase.id}`), 'case id is shown');
      assert.ok(text.includes(testCase.title), 'case title is shown');
      for (const step of testCase.steps) {
        assert.ok(text.includes(step), `step is shown: ${step}`);
      }
      assert.ok(text.includes(testCase.check), 'check criterion is shown');
      assert.ok(text.includes('note('), 'usable pattern lines are present');
      assert.ok(text.includes('tests/fixtures/sidebar/checklist.strudel'), 'full checklist is referenced');
    },
  },
  {
    name: 'every sidebar checklist case renders a distinct buffer',
    fn() {
      const rendered = CASES.map((testCase) => render_case_buffer(testCase));
      assert.equal(new Set(rendered).size, CASES.length, 'each case has its own commands');
      assert.ok(CASES.length >= 18, 'picker case is included');
    },
  },
  {
    name: 'sidebar wizard prompt can relaunch the current case',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/sidebar-manual.mjs'), 'utf8');
      assert.ok(source.includes('[r]elaunch'), 'prompt and help offer relaunch');
      assert.ok(source.includes("answer === 'r'"), 'r is handled');
      assert.ok(source.includes('relaunchCase();'), 'the current case is relaunched');
    },
  },
  {
    name: 'devicons path helper resolves an override and an installed plugin',
    fn() {
      const root = mkdtempSync(join(tmpdir(), 'strdl-devicons-'));
      try {
        const script = join(REPO_ROOT, 'scripts', 'devicons-path.sh');
        const override = join(root, 'override');
        mkdirSync(join(override, 'lua', 'nvim-web-devicons'), { recursive: true });
        const explicit = spawnSync('sh', [script], {
          encoding: 'utf8',
          env: { ...process.env, STRDL_DEVICONS_PATH: override, XDG_DATA_HOME: join(root, 'unused') },
        });
        assert.equal(explicit.status, 0, 'explicit lookup succeeds');
        assert.equal(explicit.stdout.trim(), override, 'explicit path is printed');

        const dataHome = join(root, 'data');
        const installed = join(dataHome, 'nvim', 'lazy', 'nvim-web-devicons');
        mkdirSync(join(installed, 'lua', 'nvim-web-devicons'), { recursive: true });
        const auto = spawnSync('sh', [script], {
          encoding: 'utf8',
          env: { ...process.env, STRDL_DEVICONS_PATH: '', XDG_DATA_HOME: dataHome },
        });
        assert.equal(auto.status, 0, 'auto lookup succeeds');
        assert.equal(auto.stdout.trim(), installed, 'installed plugin path is printed');

        const missing = spawnSync('sh', [script], {
          encoding: 'utf8',
          env: {
            ...process.env,
            STRDL_DEVICONS_PATH: join(root, 'absent'),
            XDG_DATA_HOME: join(root, 'empty'),
          },
        });
        assert.equal(missing.status, 0, 'a bad override fails soft');
        assert.equal(missing.stdout.trim(), '', 'no path is printed when absent');
      } finally {
        rmSync(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'sidebar wizard can toggle icons in an isolated session',
    fn() {
      assert.ok(CASES.some((testCase) => testCase.id === 'S023-devicons'),
        'devicons case is in the checklist');
      const session = readFileSync(join(REPO_ROOT, 'scripts', 'sidebar-session.sh'), 'utf8');
      assert.ok(session.includes('STRDL_SIDEBAR_ICONS'), 'session accepts the icons switch');
      assert.ok(session.includes('devicons-path.sh'), 'session exposes an installed devicons plugin');
      assert.ok(session.includes('icons = $(lua_string "$icons")'), 'session forwards icons to setup');
    },
  },
];
