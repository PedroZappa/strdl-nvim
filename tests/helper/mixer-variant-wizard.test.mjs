/**
 * Gating specs for the mixer-variant-wizard catalog and buffers (ADR-0102).
 *
 * Checks tier escalation, case shape, rendered buffer contents, selection,
 * JSONL result schema and deterministic --list / --help / TTY behavior from
 * `scripts/mixer-variant-wizard.mjs`. The human walk never runs here.
 *
 * @module tests.helper.mixer-variant-wizard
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
} from '../../scripts/mixer-variant-wizard.mjs';

/**
 * Captured output of a local child-process spawn used by these specs.
 *
 * @typedef {object} SpawnResult
 * @property {number|null} status - Exit status reported by `spawnSync`.
 * @property {string} stdout - Captured standard output.
 * @property {string} stderr - Captured standard error.
 */

/**
 * Manual case shaped as read by this spec.
 *
 * @typedef {object} VariantCaseShape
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
 * @type {function(object=, object=): Array<VariantCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<VariantCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'mixer-variant-wizard tiers escalate from baseline to stress',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'STRESS']);
      assert.equal(CASES.length, 13, 'thirteen variant cases exist');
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'mixer-variant cases cover toggles, value carry, edge cases and stress',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has a fixture`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        const text = render_case_buffer(testCase);
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps fixture line ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step ${step}`);
        }
        assert.ok(text.includes(`// CASE ${testCase.id}`), `${testCase.id} is labelled`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} shows its check`);
        assert.ok(text.includes('docs/MIXER_VARIANT_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlMixer'), `${testCase.id} names the command`);
      }
      const joined = CASES.map((item) => item.steps.join(' ')).join(' ');
      for (const needle of [':StrdlMixer studio toggle', ':StrdlMixer toggle',
        ':StrdlMixer off', ':StrdlMixerBus', ':StrdlMixer studio static',
        ':StrdlMixer studio sliders', ':StrdlMixer studio nope',
        ':StrdlHush', 'slider(', 'parent methods', 'sixteen buses',
        '<Left>/<Right>', 'UTF-16', 'undo']) {
        assert.ok(joined.includes(needle), `walk covers ${needle}`);
      }
      const byId = new Map(CASES.map((item) => [item.id, item]));
      assert.ok(byId.has('MV001-studio-toggle-baseline'), 'baseline case exists');
      assert.ok(byId.has('MV011-sixteen-bus-toggle'), 'sixteen-bus stress case exists');
      assert.ok(byId.has('MV013-unicode-and-line-shifts'), 'UTF-16 stress case exists');
    },
  },
  {
    name: 'mixer-variant selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'MV002' }).map((item) => item.id),
        ['MV002-tuned-slider-into-parent']);
      assert.deepEqual(selectCases({ tier: 'T1' }).map((item) => item.id),
        ['MV001-studio-toggle-baseline', 'MV002-tuned-slider-into-parent',
          'MV003-parent-edit-back-to-slider', 'MV004-eval-after-every-edit']);
      assert.equal(selectCases({ tier: 'STRESS' }).length, 3);
      assert.deepEqual(selectCases({ resume: true }, new Set(['MV001-studio-toggle-baseline']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'mixer-variant appends a versioned JSONL verdict line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-mixer-variant-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'MV001-studio-toggle-baseline', status: 'pass' });
        append_result(file, { case_id: 'MV008-invalid-arguments', status: 'fail', note: 'eval ran' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'MV001-studio-toggle-baseline');
        assert.equal(lines[1].note, 'eval ran');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'mixer-variant --list and --help are deterministic and --run guards TTY',
    fn() {
      const script = join(REPO_ROOT, 'scripts/mixer-variant-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('MV001-studio-toggle-baseline')
        < listed.stdout.indexOf('MV013-unicode-and-line-shifts'), 'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/MIXER_VARIANT_MANUAL.md'), 'help links the procedure');
      const piped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--run'], { encoding: 'utf8' }));
      assert.notEqual(piped.status, 0, '--run refuses piped stdin');
      assert.ok(piped.stderr.includes('--run needs an interactive terminal'), 'TTY failure is loud');
    },
  },
];
