/**
 * Deterministic gating specs for the sidebar manual-checklist generator.
 *
 * Verifies that `scripts/sidebar-manual.mjs` renders a distinct, complete case
 * buffer for every implemented sidebar feature, that each case carries the
 * expected coverage needles, and that the wizard's relaunch, devicon-path and
 * session overrides are wired up. These are local, deterministic checks: they
 * read checked-in script text and run a small shell helper in a temporary
 * directory, never a real browser, LSP server, network or visible Neovim. The
 * interactive walkthrough is opt-in and outside the gate.
 *
 * @module tests.helper.sidebar-manual
 */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { CASES, REPO_ROOT, render_case_buffer } from '../../scripts/sidebar-manual.mjs';

/**
 * Compare paths without depending on the platform separator.
 *
 * On Windows a shell helper inherits a drive-qualified XDG path and appends
 * `/` segments, so its output can mix backslashes and forward slashes.
 *
 * @param {string} path - Path to normalize for comparison.
 * @returns {string} Path with `/` separators.
 */
function portablePath(path) {
  return path.replace(/\\/g, '/');
}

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
    name: 'sidebar checklist covers every implemented sidebar feature',
    fn() {
      const byId = new Map(CASES.map((testCase) => [testCase.id, testCase]));
      assert.equal(byId.size, CASES.length, 'case ids are unique');
      const expected = {
        'S001-open': ['right-hand', 'cursor inside', 'Press ?', '<count>j/k', 'N for relative numbers', 'n/d', '<leader>sb', 'strdl.sidebar.open()', 'strdl.sidebar.focus()', 'moving the cursor'],
        'S002-word-popup': ['word popup', 'compact popup', '<Esc>', '<CR>'],
        'S003-detail': ['hover', 'K', '<CR>', 'Fold a Reference category', 'h/l only step between method columns', 'never folding'],
        'S004-resources': [
          'Tutorial', 'Dashboard', 'Snippets', 'Samples', 'Inline visuals',
          'Image backend setup', 'Info and health', 'Help reference', '<leader>sg',
          's or S on Help reference', 'vertical split',
        ],
        'S005-example': ['undo block', 'wtattack', 'no autoplay'],
        'S006-filter': ['synonym', 'gain()', 'tag', 'superdough', 'clear'],
        'S007-follow': ['pinned', 'debounce', 'Current section shows the pinned word', 'exactly once', 'by default', 'require("strdl.sidebar").pin("gain")'],
        'S008-close': ['WinClosed'],
        'S009-stop-leave': ['stopped', 'VimLeavePre'],
        'S010-disabled': ['warning', 'unchanged'],
        'S011-tabs': ['five section tabs', 'export', 'one row', '5j', '<S-Tab>', '<Left>/<Right>', '<CR>', 'number gutter', 'layout rows are blank', 'fifth stop is 5'],
        'S012-patterns': ['without evaluating', 'vertical split', 'press s'],
        'S013-sounds': ['synth', 'display-only', 'custom sample map', 'y', 'small copyable preview float', 'cancel with <Esc> or <C-c>'],
        'S014-console': [':StrdlConsole', 'bottom-right', 'Runtime Status', 'Advisory Counters', 'Event Schemas', 'without duplicating config rows', 'R'],
        'S015-settings': ['Audio', 'Editor', 'Behaviour', 'read-only', 'sidebar relative_numbers', 'press N', 'auto-eval toggle', 'grant audio consent', 'cancel with <Esc> or <C-c>', 'More Settings', 'Zen Mode', 'Reset Settings'],
        'S016-hover': ['left of the sidebar', 'return types', 'key labels', 'wrap', 'resource row'],
        'S017-resize': ['<C-w>>', '+', 'mouse drag', '36 columns'],
        'S018-reference-picker': ['fuzzy float picker', '<C-i>'],
        'S019-visual-gate': ['on|off|toggle'],
        'S020-tree': ['o', 'h', 'l', '<Tab>'],
        'S021-extras': ['git marker', 'diagnostics', 'p or P', 'Save a tracked', 'refreshes its git marker'],
        'S022-focus': ['focus returns', 'width is stable'],
        'S023-devicons': ['nvim-web-devicons', 'fallback', 'Switch to Reference', 'reference rows fall back'],
        'S024-pinned-overlays': ['tab row', 'footer', 'Press ? for help', 'scrolling', 'four rows', 'wrapped Current block', 'exactly once'],
        'S025-row-navigation': ['press j', 'Press k', 'Press G', 'group labels'],
        'S026-float-dismissal': ['dismiss', 'reopens', 'K', 'second q', '<Tab> or >'],
        'S027-method-columns': ['four method columns', '<Left>/<Right>', 'third or fourth column', 'reflow', 'resize in-session'],
        'S028-settings-groups': ['fold', 'hover', 'invalid number', 'Reset Settings'],
        'S029-audio-device': ['Default', 'PageUp', 'filter', 'unmatched name', 'cancellation'],
        'S030-file-preview': ['p or P', 'follows the cursor', 'never opened or evaluated'],
        'S031-export': [
          'Export is the active', 'runtime.io.export', 'disabled', 'bounded local data',
          'no export happens on open or selection', 'no-runtime notice', 'five-tab cycle',
        ],
      };
      for (const [id, needles] of Object.entries(expected)) {
        const testCase = byId.get(id);
        assert.ok(testCase, `checklist includes ${id}`);
        const text = [testCase.title, ...testCase.steps, testCase.check].join(' ');
        for (const needle of needles) {
          assert.ok(text.includes(needle), `${id} covers ${needle}`);
        }
      }
      const columnsCase = /** @type {{env: {WIDTH?: string, COLUMNS?: string}}} */ (byId.get('S027-method-columns'));
      assert.equal(columnsCase.env.WIDTH, '98', 'wide sidebar width is configured');
      assert.equal(columnsCase.env.COLUMNS, '120', 'wide screen is configured');
      const exportCase = /** @type {{env: {OPEN?: string, SECTION?: string}}} */ (byId.get('S031-export'));
      assert.equal(exportCase.env.OPEN, '1', 'export case opens the sidebar');
      assert.equal(exportCase.env.SECTION, 'export', 'export case selects the export section');
    },
  },
  {
    name: 'sidebar wizard and current docs avoid stale keys and removed groups',
    fn() {
      const stale = [
        ['scripts/sidebar-manual.mjs', join(REPO_ROOT, 'scripts/sidebar-manual.mjs'), [
          'and n for relative numbers',
          'press n and confirm the same session-only toggle',
          'Switch to the Patterns tab with 1',
          'collapse it with h and expand it with l',
          'Audio, Appearance, Editor and Behaviour',
          'Press <CR> on mute / unmute and confirm the action applies',
        ]],
        ['tests/fixtures/sidebar/checklist.strudel', join(REPO_ROOT, 'tests/fixtures/sidebar/checklist.strudel'), [
          'relative_numbers + n',
          'o/h/l expand and collapse',
        ]],
        ['lua/strdl/sidebar.lua', join(REPO_ROOT, 'lua/strdl/sidebar.lua'), [
          'Press n or toggle this row',
          'press n or edit reference.sidebar.relative_numbers',
        ]],
        ['doc/strdl.txt', join(REPO_ROOT, 'doc/strdl.txt'), [
          'same <CR>/o, h and l keys toggle, collapse and expand them',
        ]],
      ];
      for (const [label, path, tokens] of stale) {
        const text = readFileSync(/** @type {string} */ (path), 'utf8');
        for (const token of tokens) {
          assert.ok(!text.includes(token), `${label} has no stale token: ${token}`);
        }
      }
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
        assert.equal(portablePath(explicit.stdout.trim()), portablePath(override), 'explicit path is printed');

        const dataHome = join(root, 'data');
        const installed = join(dataHome, 'nvim', 'lazy', 'nvim-web-devicons');
        mkdirSync(join(installed, 'lua', 'nvim-web-devicons'), { recursive: true });
        const auto = spawnSync('sh', [script], {
          encoding: 'utf8',
          env: { ...process.env, STRDL_DEVICONS_PATH: '', XDG_DATA_HOME: dataHome },
        });
        assert.equal(auto.status, 0, 'auto lookup succeeds');
        assert.equal(portablePath(auto.stdout.trim()), portablePath(installed), 'installed plugin path is printed');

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
  {
    name: 'sidebar session can widen the screen for the column case',
    fn() {
      const session = readFileSync(join(REPO_ROOT, 'scripts', 'sidebar-session.sh'), 'utf8');
      assert.ok(session.includes('STRDL_SIDEBAR_COLUMNS'), 'session accepts a column override');
      assert.ok(session.includes('vim.opt.columns = checklist_columns'), 'session applies the column override');
      assert.ok(session.includes('STRDL_SIDEBAR_WIDTH'), 'session forwards the sidebar width');
    },
  },
];
