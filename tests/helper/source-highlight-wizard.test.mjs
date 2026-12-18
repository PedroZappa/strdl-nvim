/**
 * Gating specs for the source-highlight wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, rendered fixture contents, selection,
 * the JSONL result schema and deterministic `--list` / `--help` output from
 * `scripts/source-highlight-wizard.mjs`. Every check is local: the human Neovim walk is
 * documented in `docs/SOURCE_HIGHLIGHT_MANUAL.md` but never run here, and no browser,
 * visible window, server, network access or telemetry is involved.
 *
 * @module tests.helper.source-highlight-wizard
 */
/**
 * Captured output of a local child-process spawn used by these specs.
 *
 * @typedef {object} SpawnResult
 * @property {number|null} status - Exit status reported by `spawnSync`.
 * @property {string} stdout - Captured standard output.
 * @property {string} stderr - Captured standard error.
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
  SCAFFOLD_LINES,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/source-highlight-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make source-highlight-wizard
//          node scripts/source-highlight-wizard.mjs --only H002-sequential --run   (one case)
//          node scripts/source-highlight-wizard.mjs --tier T2 --run          (one tier)
//          node scripts/source-highlight-wizard.mjs --list                   (case ids)
//   nvim:  the session opens the generated case buffer.
//          :StrdlScaffold / <leader>sC  insert the template
//          :StrdlEval node / buffer     evaluate a section or the timeline
//          :StrdlHush                   stop the current set
//          :q                           return to the wizard and record a verdict
//   Full procedure: docs/SOURCE_HIGHLIGHT_MANUAL.md (opt-in; never part of make check/verify).

/**
 * Manual source-highlight case returned by the case selector.
 *
 * Only fields read by this spec are declared; the catalog may carry more.
 *
 * @typedef {object} ScaffoldCaseShape
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Template lines shown in the rendered buffer.
 * @property {string[]} steps - Manual check steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Tier complexity annotation.
 * @property {string} check - Expected check criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<ScaffoldCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<ScaffoldCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'source-highlight-wizard catalog escalates from buffer edits to stress',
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'source-highlight-wizard cases carry steps, a check and probe commands',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        assert.ok(testCase.lines.every((line) => typeof line === 'string'),
          `${testCase.id} lines are strings`);
      }
      const ids = CASES.map((item) => item.id);
      assert.ok(ids.includes('H001-one-note'), 'baseline case exists');
      assert.ok(ids.includes('H011-overlap'), 'overlap case exists');
      assert.ok(ids.includes('H021-edits'), 'stress case exists');
    },
  },
  {
    name: 'source-highlight-wizard buffers embed steps, check and a focused rerun',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps source line ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step ${step}`);
        }
        assert.ok(text.includes(`// CASE ${testCase.id}`), `${testCase.id} is labelled`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} shows its check`);
        assert.ok(text.includes('docs/SOURCE_HIGHLIGHT_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlExtmarkProbe'), `${testCase.id} names the probe command`);
      }
    },
  },
  {
    name: 'source-highlight-wizard template matches the committed real-engine fixture',
    fn() {
      const fixture = readFileSync(join(REPO_ROOT, 'tests/fixtures/scaffold/basic.strudel'), 'utf8');
      assert.equal(fixture, `${SCAFFOLD_LINES.join('\n')}\n`, 'fixture matches the wizard catalog');
    },
  },
  {
    name: 'source-highlight-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'H002' }).map((item) => item.id), ['H002-sequential']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['H010-section', 'H011-overlap', 'H012-empty-batch']);
      assert.deepEqual(selectCases({ tier: 'STRESS' }).map((item) => item.id),
        ['H020-rapid', 'H021-edits']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['H001-one-note']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'source-highlight-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-source-highlight-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'H001-one-note', status: 'pass' });
        append_result(file, { case_id: 'H002-sequential', status: 'fail', note: 'mark left early' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'H001-one-note');
        assert.equal(lines[1].status, 'fail');
        assert.equal(lines[1].note, 'mark left early');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'source-highlight-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/source-highlight-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('H001-one-note') < listed.stdout.indexOf('H021-edits'),
        'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/SOURCE_HIGHLIGHT_MANUAL.md'), 'help links the procedure');
    },
  },
];
