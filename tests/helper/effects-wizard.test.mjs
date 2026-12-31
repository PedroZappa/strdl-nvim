/**
 * Gating specs for the effect-chain wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, rendered buffer contents, selection,
 * the JSONL result schema and deterministic `--list` / `--help` output from
 * `scripts/effects-wizard.mjs`. The human walk is documented in
 * `docs/EFFECTS_MANUAL.md` and never run here; no browser, visible window,
 * audio device or network access is involved.
 *
 * @module tests.helper.effects-wizard
 */
/**
 * Captured output of a local child-process spawn used by these specs.
 *
 * @typedef {object} SpawnResult
 * @property {number|null} status - Exit status reported by `spawnSync`.
 * @property {string} stdout - Captured standard output.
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
} from '../../scripts/effects-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make effects-wizard
//          node scripts/effects-wizard.mjs --only FX010-picker-tab --run
//          node scripts/effects-wizard.mjs --list
//   nvim:  the session opens the generated case buffer.
//          :StrdlEffect / <leader>sp   pick and apply an effect chain
//          :StrdlEval buffer           evaluate after applying
//          :StrdlHush                  stop the current set
//          :q                          return to the wizard and record a verdict
//   Full procedure: docs/EFFECTS_MANUAL.md (opt-in; never in make check/verify).

/**
 * Manual effect case shaped as read by this spec.
 *
 * @typedef {object} EffectCaseShape
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Fixture lines shown in the rendered buffer.
 * @property {string[]} steps - Manual verification steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Escalation annotation.
 * @property {string} check - Expected result criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<EffectCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<EffectCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'effects-wizard tiers escalate from static apply to swap',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'T3', 'STRESS']);
      assert.equal(new Set(CASES.map((item) => item.id)).size, CASES.length);
      let previousTier = -1;
      let previousStep = 0;
      let previousComplexity = 0;
      for (const testCase of CASES) {
        const tier = TIERS.map((item) => item.id).indexOf(testCase.tier);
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'swap and play runs last');
    },
  },
  {
    name: 'effect cases cover commands, picker, sliders and resolution',
    fn() {
      assert.equal(CASES.length, 17, 'seventeen effect-chain cases exist');
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has a fixture`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
      }
      const joined = CASES.map((item) => item.steps.join(' ')).join(' ');
      for (const needle of [':StrdlEffect', '<leader>sp', '<Tab>', '<Right>',
        'warm', 'dub', 'tape', 'pluck', 'acid', 'space', 'clear', ':StrdlHush',
        'let introLead', '//', 'fx_', 'StrdlEffectInactive', 'delayfeedback',
        'room', '●', 'left mouse button', 'commented line', 'effect line']) {
        assert.ok(joined.includes(needle), `walk covers ${needle}`);
      }
    },
  },
  {
    name: 'effects-wizard covers cursor-on-effect-line and slider presentation fixes',
    fn() {
      const byId = new Map(CASES.map((item) => [item.id, item]));
      assert.ok(byId.has('FX005-comment-tag'), 'dimmed commented tag case exists');
      assert.ok(byId.has('FX014-mouse-drag-dot'), 'dot-aligned mouse drag case exists');
      assert.ok(byId.has('FX015-shared-line-names'), 'named shared-line sliders case exists');
      assert.ok(byId.has('FX022-comment-reapply'), 'commented-line reapply case exists');
      assert.ok(byId.has('FX023-effect-line-toggle'), 'effect-line toggle case exists');
      assert.ok(byId.has('FX016-default-slider-variant'),
        'default slider variant case exists');
      assert.ok((byId.get('FX016-default-slider-variant')?.steps.join(' ') ?? '')
        .includes(':StrdlEffect warm with no variant argument'),
        'FX016 exercises the no-variant effect command');
      assert.ok((byId.get('FX022-comment-reapply')?.steps.join(' ') ?? '')
        .includes('leave the cursor on that commented line'),
        'FX022 keeps the cursor on the commented line');
      assert.ok((byId.get('FX023-effect-line-toggle')?.steps.join(' ') ?? '')
        .includes('Move the cursor onto the'),
        'FX023 toggles from the active effect line');
    },
  },
  {
    name: 'effect buffers embed steps, check and a focused rerun',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps pattern line ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step ${step}`);
        }
        assert.ok(text.includes(`// CASE ${testCase.id}`), `${testCase.id} is labelled`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} shows its check`);
        assert.ok(text.includes('docs/EFFECTS_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlEffect'), `${testCase.id} names the command`);
        assert.ok(text.includes(':StrdlHush'), `${testCase.id} names hush`);
      }
    },
  },
  {
    name: 'effects-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'FX010' }).map((item) => item.id), ['FX010-picker-tab']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['FX010-picker-tab', 'FX011-slider-live', 'FX012-hand-edit-toggle',
          'FX013-generic-toggle', 'FX014-mouse-drag-dot',
          'FX015-shared-line-names', 'FX016-default-slider-variant']);
      assert.deepEqual(selectCases({ tier: 'STRESS' }).map((item) => item.id),
        ['FX030-swap-and-play']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['FX001-command-static']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'effects-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-effects-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'FX010-picker-tab', status: 'pass' });
        append_result(file, { case_id: 'FX001-command-static', status: 'fail', note: 'wrong line' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'FX010-picker-tab');
        assert.equal(lines[1].note, 'wrong line');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'effects-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/effects-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('FX001-command-static')
        < listed.stdout.indexOf('FX030-swap-and-play'), 'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/EFFECTS_MANUAL.md'), 'help links the procedure');
    },
  },
];
