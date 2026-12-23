/**
 * Structural gate for the opt-in full-window visual wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, launch seams, CLI filters and result records. The human walk itself
 * is opt-in and documented in docs/FULL_WINDOW_MANUAL.md; no real Neovim window,
 * browser, LSP server or network access is used here.
 *
 * @module tests.helper.full-window-wizard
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
} from '../../scripts/full-window-wizard.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'full-window catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((tier) => tier.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'T4', 'T5', 'STRESS']);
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
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
      assert.ok(CASES.filter((item) => item.tier === 'STRESS').every((item) =>
        item.complexity > Math.max(...CASES.filter((other) => other.tier !== 'STRESS')
          .map((other) => other.complexity))),
      'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'full-window cases carry steps, checks and launch seams',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has an expected check`);
        assert.ok(['shell', 'nvim'].includes(testCase.launch), `${testCase.id} has a launch mode`);
        if (testCase.launch === 'shell') {
          assert.ok(testCase.command && testCase.command.length > 0,
            `${testCase.id} has a repeatable command`);
          assert.deepEqual(testCase.shell_commands, [testCase.command],
            `${testCase.id} embeds its shell command`);
        } else {
          assert.equal(testCase.command, null, `${testCase.id} opens Neovim instead`);
          assert.ok(testCase.nvim_commands.length > 0,
            `${testCase.id} declares in-editor commands`);
        }
      }
      assert.ok(CASES.some((item) => item.lines.some((line) => line.includes('.pianoroll('))),
        'pianoroll() is a catalog case');
      const hydra = CASES.find((item) => item.id === 'FW014-hydra-background');
      assert.ok(hydra && hydra.lines.some((line) => line.includes('osc(')),
        'Hydra background is a catalog case');
      const initAt = hydra.lines.findIndex((line) => line.includes('initHydra('));
      const oscAt = hydra.lines.findIndex((line) => line.includes('osc('));
      assert.ok(initAt >= 0 && initAt < oscAt,
        'the Hydra case calls initHydra before osc()');
    },
  },
  {
    name: 'full-window case buffers are distinct and self-contained',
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
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/FULL_WINDOW_MANUAL.md'),
          `${testCase.id} links the procedure doc`);
        for (const command of testCase.nvim_commands) {
          assert.ok(text.includes(command), `${testCase.id} embeds its nvim command`);
        }
      }
    },
  },
  {
    name: 'full-window selector filters by tier, id and passed cases',
    fn() {
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'T2').map((item) => item.id));
      assert.deepEqual(selectCases({ only: 'FW003' }).map((item) => item.id),
        ['FW003-pianoroll']);
      const passed = new Set(['FW001-deterministic-gate']);
      assert.equal(selectCases({ resume: true }, passed).length, CASES.length - 1);
      assert.throws(() => selectCases({ tier: 'NOPE' }), /no case matches/);
    },
  },
  {
    name: 'full-window result records carry version, timestamp and verdict',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-completion-results-'));
      try {
        const file = join(dir, 'walk.jsonl');
        append_result(file, { case_id: 'FW001-deterministic-gate', status: 'pass' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION);
        assert.match(record.at, /^\d{4}-\d{2}-\d{2}T/);
        assert.equal(record.case_id, 'FW001-deterministic-gate');
        assert.equal(record.status, 'pass');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'full-window CLI list and help are deterministic without a terminal',
    fn() {
      const script = join(REPO_ROOT, 'scripts/full-window-wizard.mjs');
      const list = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' });
      assert.equal(list.status, 0, list.stderr);
      assert.ok(list.stdout.includes('FW001-deterministic-gate'));
      assert.ok(list.stdout.includes('STRESS'));
      const help = spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' });
      assert.equal(help.status, 0, help.stderr);
      assert.ok(help.stdout.includes('--no-launch'));
      assert.ok(help.stdout.includes('docs/FULL_WINDOW_MANUAL.md'));
    },
  },
];
