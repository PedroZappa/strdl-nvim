/**
 * Gating specs for the audio sample audit wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, rendered buffer contents, selection,
 * the JSONL result schema and deterministic `--list` / `--help` output from
 * `scripts/samples-wizard.mjs`. The human listening walk is documented in
 * `docs/SAMPLES_MANUAL.md` and never run here; no browser, visible window,
 * audio device or network access is involved.
 *
 * @module tests.helper.samples-wizard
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
} from '../../scripts/samples-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make samples-wizard
//          node scripts/samples-wizard.mjs --only SA011-ride --run
//          node scripts/samples-wizard.mjs --list
//   nvim:  the session opens the generated sample buffer.
//          :StrdlEval buffer    play the sample check
//          :StrdlHush           stop the current set
//          :q                   return to the wizard and record a verdict
//   Full procedure: docs/SAMPLES_MANUAL.md (opt-in; never in make check/verify).

/**
 * Manual sample case shaped as read by this spec.
 *
 * @typedef {object} SampleCaseShape
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Pattern lines shown in the rendered buffer.
 * @property {string[]} steps - Manual listening steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Escalation annotation.
 * @property {string} check - Expected listening judgement criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<SampleCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<SampleCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'samples-wizard tiers escalate from default drums to kit blend',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'T3', 'T4', 'STRESS']);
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'kit blend runs last');
    },
  },
  {
    name: 'sample cases are backed by short playable patterns',
    fn() {
      assert.equal(CASES.length, 16, 'sixteen sample cases exist');
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has a pattern`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
      }
      const ids = CASES.map((item) => item.id);
      for (const sound of ['bd', 'sd', 'hh', 'cp', 'rim', 'cr', 'ride',
        'sine', 'triangle', 'sawtooth', 'square', 'gm_tenor_sax',
        'gm_trumpet', 'gm_electric_piano_1']) {
        assert.ok(ids.some((id) => id.includes(sound)), `${sound} is audited`);
      }
    },
  },
  {
    name: 'sample buffers embed steps, check and a focused rerun',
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
        assert.ok(text.includes('docs/SAMPLES_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlEval buffer'), `${testCase.id} names eval`);
        assert.ok(text.includes(':StrdlHush'), `${testCase.id} names hush`);
      }
    },
  },
  {
    name: 'samples-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'SA011' }).map((item) => item.id), ['SA011-ride']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['SA010-cr', 'SA011-ride', 'SA012-ride-cr']);
      assert.deepEqual(selectCases({ tier: 'STRESS' }).map((item) => item.id),
        ['SA040-kit-blend']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['SA001-bd']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'samples-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-samples-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'SA011-ride', status: 'pass' });
        append_result(file, { case_id: 'SA001-bd', status: 'fail', note: 'no kick' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'SA011-ride');
        assert.equal(lines[1].note, 'no kick');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'samples-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/samples-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('SA001-bd') < listed.stdout.indexOf('SA040-kit-blend'),
        'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/SAMPLES_MANUAL.md'), 'help links the procedure');
    },
  },
];
