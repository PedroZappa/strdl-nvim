/**
 * Gating specs for the mixer-performance wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, rendered buffer contents, selection,
 * JSONL result schema, menu catalog agreement and deterministic --list /
 * --help output from `scripts/mixer-perf-wizard.mjs`. The human walk is
 * documented in `docs/MIXER_PERF_MANUAL.md` and never run here.
 *
 * @module tests.helper.mixer-perf-wizard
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
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { WIZARDS } from '../../scripts/menu.mjs';
import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/mixer-perf-wizard.mjs';

/**
 * Manual mixer-performance case shaped as read by this spec.
 *
 * @typedef {object} PerfCaseShape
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
 * @type {function(object=, object=): Array<PerfCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<PerfCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'mixer-perf-wizard tiers escalate from baseline to stress',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'STRESS']);
      assert.equal(CASES.length, 8, 'eight performance cases exist');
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress playback runs last');
    },
  },
  {
    name: 'mixer-perf cases cover shape, sliders, orbits and playback',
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
        assert.ok(text.includes('docs/MIXER_PERF_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlMixer'), `${testCase.id} names the command`);
      }
      const joined = CASES.map((item) => item.steps.join(' ')).join(' ');
      for (const needle of [':StrdlMixer studio', ':StrdlMixer off',
        ':StrdlMixerBus', '.orbit(2)', '.roomsize(4)', '.dry(0)',
        ':StrdlEnableAudio', ':StrdlEval buffer', ':StrdlHush']) {
        assert.ok(joined.includes(needle), `walk covers ${needle}`);
      }
    },
  },
  {
    name: 'mixer-perf-wizard is registered in the opt-in catalog',
    fn() {
      const entry = WIZARDS.find((item) => item.id === 'mixer-perf-wizard');
      assert.ok(entry, 'menu catalog registers the wizard');
      assert.deepEqual(entry.args, ['scripts/mixer-perf-wizard.mjs', '--run']);
      assert.ok(existsSync(join(REPO_ROOT, entry.args[0])), 'wizard script exists');
      const makefile = readFileSync(join(REPO_ROOT, 'Makefile'), 'utf8');
      assert.ok(makefile.includes('mixer-perf-wizard: ; @node scripts/menu.mjs --menu wizards --select $@'),
        'Makefile exposes a hidden alias');
      assert.ok(!/^mixer-perf-wizard:.*##/m.test(makefile),
        'alias stays hidden from make help');
      assert.ok(existsSync(join(REPO_ROOT, 'docs/MIXER_PERF_MANUAL.md')),
        'procedure manual exists');
    },
  },
  {
    name: 'mixer-perf-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'MP001' }).map((item) => item.id),
        ['MP001-single-bus-baseline']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['MP003-stem-slider-sweep', 'MP004-bus-chain-slider-sweep',
          'MP005-added-bus-orbit', 'MP006-variant-swap-under-playback']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['MP001-single-bus-baseline']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'mixer-perf-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-mixer-perf-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'MP001-single-bus-baseline', status: 'pass' });
        append_result(file, { case_id: 'MP007-house-all-layers', status: 'fail', note: 'chop' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'MP001-single-bus-baseline');
        assert.equal(lines[1].note, 'chop');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'mixer-perf-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/mixer-perf-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('MP001-single-bus-baseline')
        < listed.stdout.indexOf('MP008-preset-churn-stress'), 'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/MIXER_PERF_MANUAL.md'), 'help links the procedure');
    },
  },
];
