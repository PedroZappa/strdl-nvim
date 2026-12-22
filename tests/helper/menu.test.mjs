/**
 * Deterministic specs for the opt-in menu catalogs and selector CLI.
 *
 * Checks that both catalogs stay in sync with the hidden Make aliases, that
 * every referenced local script exists, that selection and invocation helpers
 * are pure and predictable, and that `--list`, `--help` and invalid-input CLI
 * paths behave without launching a wizard or requiring a terminal.
 *
 * @module tests.helper.menu
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

import {
  HELP,
  MENUS,
  REAL_CHECKS,
  REPO_ROOT,
  WIZARDS,
  build_invocation,
  interactive_select,
  parse_args,
  render_menu,
  resolve_entry,
} from '../../scripts/menu.mjs';

/** Read the Makefile once for catalog/alias drift checks. */
const MAKEFILE = readFileSync(join(REPO_ROOT, 'Makefile'), 'utf8');

/**
 * Extract the hidden alias target names for one menu catalog.
 *
 * Each documented target name is a one-line delegation to the menu script so
 * static drift guards and `make help` keep their expected shape.
 *
 * @param {string} makefile - Full Makefile text.
 * @param {string} menu - Catalog name embedded in the alias recipe.
 * @returns {string[]} Target names in Makefile order.
 */
function alias_ids(makefile, menu) {
  const suffix = `: ; @node scripts/menu.mjs --menu ${menu} --select $@ -- $(ARGS)`;
  return makefile.split('\n')
    .filter((line) => line.endsWith(suffix))
    .map((line) => line.slice(0, -suffix.length).trim());
}

/**
 * Run the menu CLI locally with colour disabled and capture its output.
 *
 * @param {string[]} args - Arguments passed after the script path.
 * @returns {{status: number|null, stdout: string, stderr: string}} Child output.
 */
function run_menu(args) {
  return spawnSync(process.execPath, ['scripts/menu.mjs', ...args], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
    env: { ...process.env, NO_COLOR: '1' },
  });
}

/** Cases asserting catalog structure, Make alias agreement and CLI behaviour. */
export default [
  {
    name: 'wizard catalog matches hidden Make aliases and local scripts',
    fn() {
      const ids = WIZARDS.map((entry) => entry.id);
      assert.equal(new Set(ids).size, ids.length);
      assert.deepEqual([...alias_ids(MAKEFILE, 'wizards')].sort(), [...ids].sort());
      for (const entry of WIZARDS) {
        assert.equal(entry.command, 'node');
        assert.deepEqual(entry.args, [`scripts/${entry.id}.mjs`, '--run']);
        assert.ok(existsSync(join(REPO_ROOT, entry.args[0])), `${entry.id} script exists`);
        assert.ok(entry.title.length > 0 && entry.description.length > 0);
        assert.ok(!new RegExp(`^${entry.id}:.*##`, 'm').test(MAKEFILE),
          `${entry.id} stays hidden from make help`);
      }
      assert.equal(WIZARDS.find((entry) => entry.id === 'animate-parity')?.group, 'deferred');
    },
  },
  {
    name: 'real-check catalog matches hidden Make aliases, flags and local scripts',
    fn() {
      const ids = REAL_CHECKS.map((entry) => entry.id);
      assert.equal(new Set(ids).size, ids.length);
      assert.deepEqual([...alias_ids(MAKEFILE, 'real-checks')].sort(), [...ids].sort());
      for (const entry of REAL_CHECKS) {
        assert.ok(['node', 'sh', 'nvim'].includes(entry.command));
        const script = entry.args.find((arg) => arg.startsWith('tests/integration/'));
        assert.ok(script, `${entry.id} references an integration script`);
        assert.ok(existsSync(join(REPO_ROOT, script)), `${entry.id} script exists`);
        const flags = Object.keys(entry.env);
        assert.equal(flags.length, 1, `${entry.id} sets one opt-in flag`);
        assert.equal(entry.env[flags[0]], '1');
        assert.ok(flags[0].startsWith('STRDL_'));
        assert.ok(!new RegExp(`^${entry.id}:.*##`, 'm').test(MAKEFILE),
          `${entry.id} stays hidden from make help`);
      }
      assert.deepEqual(REAL_CHECKS.find((entry) => entry.id === 'io-fake-peers')?.args, [
        '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE',
        '-l', 'tests/integration/io_fake_peers.lua',
      ]);
    },
  },
  {
    name: 'resolve_entry accepts indexes, exact ids and unique id substrings',
    fn() {
      assert.equal(resolve_entry(WIZARDS, '1'), WIZARDS[0]);
      assert.equal(resolve_entry(WIZARDS, '18'), WIZARDS[17]);
      assert.equal(resolve_entry(WIZARDS, '  extmarks-wizard  '),
        WIZARDS.find((entry) => entry.id === 'extmarks-wizard'));
      assert.equal(resolve_entry(WIZARDS, 'SCOPE-PARITY'),
        WIZARDS.find((entry) => entry.id === 'scope-parity'));
      assert.equal(resolve_entry(WIZARDS, '0'), null);
      assert.equal(resolve_entry(WIZARDS, '19'), null);
      assert.equal(resolve_entry(WIZARDS, ''), null);
      assert.equal(resolve_entry(WIZARDS, 'parity'), null);
      assert.equal(resolve_entry(WIZARDS, 'missing'), null);
    },
  },
  {
    name: 'render_menu prints ordered numbered entries and group headers',
    fn() {
      const text = render_menu('wizards', WIZARDS);
      assert.ok(text.includes('== core =='));
      assert.ok(text.includes('== parity =='));
      assert.ok(text.includes('== deferred =='));
      WIZARDS.forEach((entry, index) => {
        assert.ok(text.includes(`${String(index + 1).padStart(2)}) ${entry.id}`));
      });
      assert.equal(text, render_menu('wizards', WIZARDS));
    },
  },
  {
    name: 'build_invocation merges opt-in flags, NVIM override and extra args',
    fn() {
      const entry = REAL_CHECKS.find((item) => item.id === 'io-fake-peers');
      assert.ok(entry);
      const invocation = build_invocation(entry, ['--extra']);
      assert.equal(invocation.env.STRDL_IO_PEERS, '1');
      assert.equal(invocation.command, process.env.NVIM || 'nvim');
      assert.equal(invocation.env.NVIM, process.env.NVIM);
      assert.deepEqual(invocation.args, [...entry.args, '--extra']);
      assert.deepEqual(entry.args, [
        '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE',
        '-l', 'tests/integration/io_fake_peers.lua',
      ]);
    },
  },
  {
    name: 'parse_args handles options, forwarded extras and unknown flags',
    fn() {
      assert.deepEqual(parse_args(['--menu', 'wizards', '--select', 'extmarks-wizard',
        '--', '--only', 'E004']), {
        menu: 'wizards',
        list: false,
        help: false,
        select: 'extmarks-wizard',
        extra: ['--only', 'E004'],
      });
      assert.equal(parse_args(['--list', '-h']).help, true);
      assert.throws(() => parse_args(['--bogus']), /unknown option/);
      assert.deepEqual(Object.keys(MENUS), ['wizards', 'real-checks']);
    },
  },
  {
    name: 'menu CLI prints deterministic help and lists both catalogs',
    fn() {
      const help = run_menu(['--help']);
      assert.equal(help.status, 0);
      assert.equal(help.stdout.trim(), HELP);
      for (const name of Object.keys(MENUS)) {
        const listed = run_menu(['--menu', name, '--list']);
        assert.equal(listed.status, 0);
        assert.ok(listed.stdout.includes(`strdl.nvim — ${name}`));
        for (const entry of MENUS[name]) {
          assert.ok(listed.stdout.includes(entry.id));
        }
      }
    },
  },
  {
    name: 'interactive_select prints the menu, rejects bad answers and quits',
    async fn() {
      /** @type {string[]} */
      const printed = [];
      /** @type {string[]} */
      const prompts = [];
      const answers = ['', 'bogus', 'q'];
      const chosen = await interactive_select('wizards', WIZARDS, {
        isTTY: true,
        print: (text) => printed.push(text),
        question: async (query) => { prompts.push(query); return answers.shift() ?? 'q'; },
      });
      assert.equal(chosen, null);
      assert.equal(printed.length, 2);
      assert.ok(printed[0].includes('strdl.nvim — wizards'));
      assert.ok(printed[0].includes('extmarks-wizard'));
      assert.equal(printed[1], 'Unknown or ambiguous selection: bogus');
      assert.equal(prompts.length, 3);
      const picked = await interactive_select('real-checks', REAL_CHECKS, {
        isTTY: true,
        print: () => {},
        question: async () => 'real-scope-waveform',
      });
      assert.equal(picked?.id, 'real-scope-waveform');
    },
  },
  {
    name: 'importing the menu module does not run the CLI',
    fn() {
      const imported = spawnSync(process.execPath,
        ['-e', "import('./scripts/menu.mjs').then(() => {})"],
        { cwd: REPO_ROOT, encoding: 'utf8' });
      assert.equal(imported.status, 0);
      assert.equal(imported.stdout, '');
      assert.equal(imported.stderr, '');
    },
  },
  {
    name: 'menu CLI rejects invalid menus, entries and non-interactive prompting',
    fn() {
      const badMenu = run_menu(['--menu', 'unknown', '--list']);
      assert.equal(badMenu.status, 1);
      assert.ok(badMenu.stderr.includes('unknown --menu'));
      const badEntry = run_menu(['--menu', 'wizards', '--select', 'missing']);
      assert.equal(badEntry.status, 1);
      assert.ok(badEntry.stderr.includes('unknown entry: missing'));
      const noTty = run_menu(['--menu', 'wizards']);
      assert.equal(noTty.status, 1);
      assert.ok(noTty.stderr.includes('needs a terminal'));
    },
  },
];
