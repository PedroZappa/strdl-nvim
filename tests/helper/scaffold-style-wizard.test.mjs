/**
 * Gating specs for the stylistic scaffold-assessment wizard catalogue.
 *
 * Checks tier escalation, case shape, fixture-backed buffers, selection, the
 * JSONL result schema and deterministic `--list` / `--help` output from
 * `scripts/scaffold-style-wizard.mjs`. The human listening walk is documented
 * in `docs/SCAFFOLD_STYLE_MANUAL.md` and never run here; no browser, visible
 * window, server or network access is involved.
 *
 * @module tests.helper.scaffold-style-wizard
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

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/scaffold-style-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make scaffold-style-wizard
//          node scripts/scaffold-style-wizard.mjs --only ST006-jazz --run
//          node scripts/scaffold-style-wizard.mjs --list
//   nvim:  the session opens the generated style fixture.
//          :StrdlEval buffer    play the bundled style
//          :StrdlHush           stop the current set
//          :q                   return to the wizard and record a verdict
//   Full procedure: docs/SCAFFOLD_STYLE_MANUAL.md (opt-in; never in make check/verify).

/**
 * Manual style case shaped as read by this spec.
 *
 * @typedef {object} StyleCaseShape
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Fixture lines shown in the rendered buffer.
 * @property {string[]} steps - Manual listening steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Escalation annotation.
 * @property {string} check - Expected stylistic judgement criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<StyleCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<StyleCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'scaffold-style-wizard tiers escalate from bundled feel to contrast',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'STRESS']);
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'contrast runs last');
    },
  },
  {
    name: 'style cases are backed by committed generated fixtures',
    fn() {
      assert.equal(CASES.length, 10, 'ten stylistic cases exist');
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 20, `${testCase.id} carries a playable fixture`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        assert.ok(testCase.lines.some((line) => line.startsWith('arrange(')),
          `${testCase.id} fixture has an arrange timeline`);
      }
      const ids = CASES.map((item) => item.id);
      for (const style of ['minimal', 'house', 'techno', 'breakbeat', 'ambient', 'jazz', 'cinematic']) {
        assert.ok(ids.some((id) => id.includes(style)), `${style} style is assessed`);
        const fixture = join(REPO_ROOT, 'tests/fixtures/scaffold', `style-${style}.strudel`);
        assert.ok(existsSync(fixture), `${style} fixture exists`);
      }
    },
  },
  {
    name: 'style buffers embed steps, check and a focused rerun',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps fixture line ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step ${step}`);
        }
        assert.ok(text.includes(`// CASE ${testCase.id}`), `${testCase.id} is labelled`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} shows its check`);
        assert.ok(text.includes('docs/SCAFFOLD_STYLE_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlEval buffer'), `${testCase.id} names eval`);
        assert.ok(text.includes(':StrdlHush'), `${testCase.id} names hush`);
      }
    },
  },
  {
    name: 'style-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'ST006' }).map((item) => item.id), ['ST006-jazz']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['ST010-comment-readability', 'ST011-section-arc']);
      assert.deepEqual(selectCases({ tier: 'STRESS' }).map((item) => item.id),
        ['ST020-style-contrast']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['ST001-minimal']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'style-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-style-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'ST006-jazz', status: 'pass' });
        append_result(file, { case_id: 'ST002-house', status: 'fail', note: 'not house' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'ST006-jazz');
        assert.equal(lines[1].note, 'not house');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'style-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/scaffold-style-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('ST001-minimal') < listed.stdout.indexOf('ST020-style-contrast'),
        'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/SCAFFOLD_STYLE_MANUAL.md'), 'help links the procedure');
    },
  },
];
