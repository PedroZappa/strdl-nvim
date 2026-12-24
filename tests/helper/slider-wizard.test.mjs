/**
 * Deterministic structure gate for the opt-in slider wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered fixture
 * buffers, CLI filters and result records. The human walk itself stays opt-in
 * and is documented in docs/SLIDER_MANUAL.md; no real Neovim window, browser,
 * LSP server or network access is used here.
 *
 * @module tests.helper.slider-wizard
 */
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';

import { findSliderCalls } from '../../runtime-helper/public/slider-options.mjs';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/slider-wizard.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'slider catalog escalates through tiers and ends in stress',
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
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'slider cases carry steps, checks and launch seams',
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
      assert.ok(CASES.some((item) => item.lines.some((line) => line.includes('slider('))),
        'slider() is a catalog case');
      assert.ok(CASES.some((item) => item.nvim_commands.includes(':StrdlSlider')),
        'the toggle command is exercised');
      assert.ok(CASES.some((item) => item.id === 'SL009-text-change-refresh'
        && item.check.includes('TextChanged')), 'text-change refresh is exercised');
      assert.ok(CASES.some((item) => item.id === 'SL010-nearest-column'
        && item.lines[0].split('slider(').length - 1 === 2),
        'nearest-column selection on a shared line is exercised');
      assert.ok(CASES.some((item) => item.id === 'SL011-opt-in-mouse-drag'
        && item.env?.STRDL_SESSION_SLIDER_MOUSE === '1'),
        'opt-in mouse dragging is launched with the session flag');
    },
  },
  {
    name: 'slider case buffers are distinct and self-contained',
    fn() {
      const rendered = CASES.map((testCase) => render_case_buffer(testCase));
      assert.equal(new Set(rendered).size, CASES.length, 'each case has its own buffer');
      for (const [index, testCase] of CASES.entries()) {
        const text = rendered[index];
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(testCase.title), `${testCase.id} title is shown`);
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} step is shown`);
        }
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/SLIDER_MANUAL.md'),
          `${testCase.id} links the procedure doc`);
        for (const command of testCase.nvim_commands) {
          assert.ok(text.includes(command), `${testCase.id} embeds its nvim command`);
        }
      }
    },
  },
  {
    name: 'multi-slider case uses audible drum and synth lines',
    fn() {
      const twoSliders = CASES.find((item) => item.id === 'SL006-two-sliders');
      assert.ok(twoSliders, 'the two-slider case exists');
      assert.equal(twoSliders.lines.length, 2, 'two slider lines are present');
      assert.ok(twoSliders.lines[0].startsWith('s("bd sd")'),
        'drums use s() for sample playback; note("bd sd") is not a note');
      assert.ok(twoSliders.lines[1].startsWith('note("c4 e4")'),
        'the second line uses pitched notes');
      assert.equal(twoSliders.lines.filter((line) => line.includes('slider(')).length, 2,
        'each line carries one independent slider');
    },
  },
  {
    name: 'comment and string masking case evaluates without mini-notation errors',
    fn() {
      const masking = CASES.find((item) => item.id === 'SL008-comments-and-strings');
      assert.ok(masking, 'the masking case exists');
      assert.equal(masking.lines.length, 3, 'comment, string and slider lines are present');
      assert.ok(masking.lines[1].includes("'a.slider(0.3)'"),
        'the string uses single quotes; double quotes are parsed as Strudel mini notation and raise a syntax error');
      const sliders = findSliderCalls(masking.lines.join('\n'));
      assert.equal(sliders.length, 1, 'exactly one real slider is detected');
      assert.equal(sliders[0].args[0], '0.5', 'the real slider keeps its value');
    },
  },
  {
    name: 'slider selector filters by tier, id and passed cases',
    fn() {
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'T2').map((item) => item.id));
      assert.deepEqual(selectCases({ only: 'SL003' }).map((item) => item.id),
        ['SL003-single-defaults']);
      const passed = new Set(['SL003-single-defaults']);
      assert.equal(selectCases({ resume: true }, passed).length, CASES.length - 1,
        'passed cases are skipped');
      assert.throws(() => selectCases({ only: 'nonexistent' }));
    },
  },
  {
    name: 'slider CLI lists cases and records JSONL verdicts without launching',
    fn() {
      const list = spawnSync('node', ['scripts/slider-wizard.mjs', '--list'], {
        cwd: REPO_ROOT, encoding: 'utf8',
      });
      assert.equal(list.status, 0, '--list exits cleanly');
      assert.ok(list.stdout.includes('SL001-baseline-gate'));
      assert.ok(list.stdout.includes('STRESS'));
      const dir = mkdtempSync(join(tmpdir(), 'strdl-slider-wizard-test-'));
      try {
        const results = join(dir, 'results.jsonl');
        append_result(results, {
          case_id: 'SL003-single-defaults',
          title: 'single slider adjusts live with <Right>/<Left>',
          tier: 'T2',
          status: 'pass',
        });
        const line = JSON.parse(readFileSync(results, 'utf8').trim());
        assert.equal(line.version, CHECKLIST_VERSION);
        assert.equal(line.case_id, 'SL003-single-defaults');
        assert.equal(line.status, 'pass');
        assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
];
