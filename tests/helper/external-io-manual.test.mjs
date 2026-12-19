/**
 * Structural gate for the opt-in external I/O wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, filters, result records and a deterministic terminal-free CLI.
 * The human walk itself is opt-in and documented in docs/EXTERNAL_IO_MANUAL.md;
 * no real browser, device, network or visible window is involved here.
 *
 * @module tests.helper.external-io-manual
 */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/external-io-manual.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));


/** Structural, CLI and result-helper cases for the external I/O wizard. */
export default [
  {
    name: 'external I/O catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((tier) => tier.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'T4', 'STRESS']);
      assert.equal(new Set(CASES.map((item) => item.id)).size, CASES.length);
      let previousTier = -1;
      let previousStep = 0;
      let previousComplexity = 0;
      for (const testCase of CASES) {
        const tier = order.indexOf(testCase.tier);
        assert.ok(tier >= 0, `${testCase.id} has a known tier`);
        if (tier > previousTier) {
          previousStep = 0;
        } else {
          assert.equal(tier, previousTier, `${testCase.id} keeps tier order`);
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases inside its tier`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'the real-device tier runs last');
      assert.ok(CASES.filter((item) => item.tier === 'STRESS').every((item) => item.complexity
        > Math.max(...CASES.filter((other) => other.tier !== 'STRESS').map((other) => other.complexity))),
      'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'external I/O cases carry steps, checks and a launch mode',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has an expected check`);
        assert.ok(['shell', 'nvim'].includes(testCase.launch), `${testCase.id} has a launch mode`);
        if (testCase.launch === 'shell') {
          assert.ok(testCase.command && testCase.command.startsWith('make '),
            `${testCase.id} has a repeatable opt-in command`);
        } else {
          assert.equal(testCase.command, null, `${testCase.id} opens Neovim instead`);
        }
      }
    },
  },
  {
    name: 'external I/O case buffers are distinct and self-contained',
    fn() {
      const rendered = CASES.map((testCase) => render_case_buffer(testCase));
      assert.equal(new Set(rendered).size, CASES.length, 'each case has its own buffer');
      for (const [index, testCase] of CASES.entries()) {
        const text = rendered[index];
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(testCase.title), `${testCase.id} title is shown`);
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} step is shown: ${step}`);
        }
        assert.ok(text.includes(`Check: ${testCase.check}`), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/EXTERNAL_IO_MANUAL.md'), `${testCase.id} names the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} has a focused rerun`);
        for (const command of testCase.shell_commands || []) {
          assert.ok(text.includes(`shell (separate terminal, not Neovim): ${command}`),
            `${testCase.id} labels shell command as external: ${command}`);
        }
        for (const command of testCase.nvim_commands || []) {
          assert.ok(text.includes(`nvim:  ${command}`), `${testCase.id} embeds Neovim command: ${command}`);
        }
      }
    },
  },
  {
    name: 'external I/O Neovim cases lead with their in-editor commands',
    fn() {
      const nvimCases = CASES.filter((item) => item.launch === 'nvim');
      assert.ok(nvimCases.length > 0, 'at least one case opens Neovim');
      for (const testCase of nvimCases) {
        const text = render_case_buffer(testCase);
        const lines = text.split('\n');
        assert.equal(lines[0], '// Commands (run in order):',
          `${testCase.id} opens with the ordered commands`);
        const commandCount = (testCase.shell_commands || []).length
          + (testCase.nvim_commands || []).length;
        for (const command of testCase.nvim_commands || []) {
          assert.ok(lines.slice(0, commandCount + 3).some((line) => line.includes(command)),
            `${testCase.id} shows ${command} at the top`);
        }
        assert.ok(lines.findIndex((line) => line === testCase.lines[0]) > commandCount,
          `${testCase.id} lists commands before the Strudel source`);
      }
      for (const testCase of CASES.filter((item) => item.launch === 'shell')) {
        assert.ok(render_case_buffer(testCase).startsWith('// Commands (run in order):'),
          `${testCase.id} opens with the ordered command block`);
      }
    },
  },
  {
    name: 'external I/O wizard opens the generated case buffer',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/external-io-manual.mjs'), 'utf8');
      assert.ok(source.includes('STRDL_SESSION_FILE: file'),
        'the generated case path is exported to the dev session');
      assert.ok(source.includes("['scripts/dev-session.sh']"),
        'the wizard delegates to the dev session');
    },
  },
  {
    name: 'external I/O filters select cases by id, tier and prior pass',
    fn() {
      assert.equal(selectCases({}).length, CASES.length, 'no filter selects every case');
      assert.deepEqual(selectCases({ tier: 'T3' }).map((item) => item.id), ['I004-osc-loopback'],
        'tier filter works');
      assert.deepEqual(selectCases({ tier: 'T4' }).map((item) => item.id), [
        'I006-device-discovery', 'I007-pick-device', 'I008-daw-audible',
      ], 'the DAW send tier selects its escalating cases in order');
      assert.deepEqual(selectCases({ only: 'I001' }).map((item) => item.id), ['I001-wav-export'],
        'id substring filter works');
      assert.deepEqual(selectCases({ resume: true }, new Set(['I001-wav-export']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id),
      'resume skips a previously passed case');
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/, 'an empty filter fails loudly');
    },
  },
  {
    name: 'external I/O result records carry version, time and verdict',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-io-manual-'));
      try {
        const file = join(dir, 'result.jsonl');
        append_result(file, { case_id: 'I001-wav-export', status: 'pass' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION, 'version is stamped');
        assert.ok(!Number.isNaN(Date.parse(record.at)), 'timestamp is ISO formatted');
        assert.equal(record.case_id, 'I001-wav-export', 'case id is recorded');
        assert.equal(record.status, 'pass', 'verdict is recorded');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'external I/O CLI is deterministic and needs no terminal',
    fn() {
      const script = join(REPO_ROOT, 'scripts', 'external-io-manual.mjs');
      const env = { ...process.env, NO_COLOR: '1', STRDL_NO_COLOR: '' };
      const list = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(list.status, 0, '--list exits successfully');
      assert.ok(list.stdout.includes('I001-wav-export'), '--list shows the first case');
      assert.ok(list.stdout.includes('STRESS'), '--list shows the stress tier');
      const again = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(again.stdout, list.stdout, '--list is deterministic');
      const help = spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8', env });
      assert.equal(help.status, 0, '--help exits successfully');
      assert.ok(help.stdout.includes('--no-launch'), '--help lists standard flags');
      assert.ok(help.stdout.includes('[r]elaunch'), '--help lists relaunch');
    },
  },
];
