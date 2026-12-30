/**
 * Gating specs for the song-structure scaffold wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, rendered fixture contents, selection,
 * the JSONL result schema and deterministic `--list` / `--help` output from
 * `scripts/scaffold-wizard.mjs`. Every check is local: the human Neovim walk is
 * documented in `docs/SCAFFOLD_MANUAL.md` but never run here, and no browser,
 * visible window, server, network access or telemetry is involved.
 *
 * @module tests.helper.scaffold-wizard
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
} from '../../scripts/scaffold-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make scaffold-wizard
//          node scripts/scaffold-wizard.mjs --only S002-undo --run   (one case)
//          node scripts/scaffold-wizard.mjs --tier T2 --run          (one tier)
//          node scripts/scaffold-wizard.mjs --list                   (case ids)
//   nvim:  the session opens the generated case buffer.
//          :StrdlScaffold / <leader>sC  insert the template
//          :StrdlEval node / buffer     evaluate a section or the timeline
//          :StrdlHush                   stop the current set
//          :q                           return to the wizard and record a verdict
//   Full procedure: docs/SCAFFOLD_MANUAL.md (opt-in; never part of make check/verify).

/**
 * Manual scaffold case returned by the case selector.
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
    name: 'scaffold-wizard catalog escalates from buffer edits to stress',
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'scaffold-wizard cases carry steps, a check and scaffold commands',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        assert.ok(testCase.lines.every((line) => typeof line === 'string'),
          `${testCase.id} lines are strings`);
      }
      const ids = CASES.map((item) => item.id);
      assert.ok(ids.includes('S001-insert'), 'insert case exists');
      assert.ok(ids.includes('S011-arrange'), 'arrange playback case exists');
      for (const testCase of CASES) {
        const inserts = /:StrdlScaffoldWizard|<leader>sW|:StrdlScaffold,/.test(
          testCase.steps.join(' '));
        if (inserts) {
          assert.ok(testCase.lines.every((line) => !/^(const |arrange\(|setcpm\()/.test(line)),
            `${testCase.id} starts without a scaffold so the insert is the only one`);
        }
      }
      assert.ok(ids.includes('S030-motif-voice-split'), 'decoupled editing case exists');
      assert.ok(ids.includes('S031-motif-styles'), 'motif style case exists');
      assert.ok(ids.includes('S032-polyrhythmic-layers'), 'layered motif case exists');
      assert.ok(ids.includes('S040-retune'), 'retune case exists');
      assert.ok(ids.includes('S041-arc-density'), 'arc and density case exists');
      assert.ok(ids.includes('S042-style-bundle'), 'style bundle case exists');
      assert.ok(ids.includes('S043-sketch-density'), 'sketch density case exists');
      assert.ok(ids.includes('S044-ensemble-counter'), 'ensemble counter case exists');
      assert.ok(ids.includes('S045-harmony-retune'), 'harmony retune case exists');
      assert.ok(ids.includes('S020-edit-reeval'), 'stress case exists');
    },
  },
  {
    name: 'scaffold-wizard buffers embed steps, check and a focused rerun',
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
        assert.ok(text.includes('docs/SCAFFOLD_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlScaffold'), `${testCase.id} names the command`);
        assert.ok(text.includes(':StrdlScaffoldWizard'), `${testCase.id} names the wizard`);
        assert.ok(text.includes(':StrdlScaffoldRetune'), `${testCase.id} names retune`);
      }
    },
  },
  {
    name: 'scaffold-wizard template matches the committed real-engine fixture',
    fn() {
      const fixture = readFileSync(join(REPO_ROOT, 'tests/fixtures/scaffold/basic.strudel'), 'utf8');
      assert.equal(fixture, `${SCAFFOLD_LINES.join('\n')}\n`, 'fixture matches the wizard catalog');
    },
  },
  {
    name: 'scaffold-wizard selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'S002' }).map((item) => item.id), ['S002-undo']);
      assert.deepEqual(selectCases({ tier: 'T2' }).map((item) => item.id),
        ['S010-section-eval', 'S011-arrange']);
      assert.deepEqual(selectCases({ tier: 'T3' }).map((item) => item.id),
        ['S030-motif-voice-split', 'S031-motif-styles', 'S032-polyrhythmic-layers']);
      assert.deepEqual(selectCases({ tier: 'T4' }).map((item) => item.id),
        ['S040-retune', 'S041-arc-density', 'S042-style-bundle',
          'S043-sketch-density', 'S044-ensemble-counter',
          'S045-harmony-retune']);
      assert.deepEqual(selectCases({ tier: 'STRESS' }).map((item) => item.id),
        ['S020-edit-reeval']);
      assert.deepEqual(selectCases({ resume: true }, new Set(['S001-insert']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'scaffold-wizard appends a versioned JSONL result line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-scaffold-wizard-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'S001-insert', status: 'pass' });
        append_result(file, { case_id: 'S002-undo', status: 'fail', note: 'partial undo' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'S001-insert');
        assert.equal(lines[1].status, 'fail');
        assert.equal(lines[1].note, 'partial undo');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'scaffold-wizard --list and --help are deterministic',
    fn() {
      const script = join(REPO_ROOT, 'scripts/scaffold-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('S001-insert') < listed.stdout.indexOf('S020-edit-reeval'),
        'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/SCAFFOLD_MANUAL.md'), 'help links the procedure');
    },
  },
];
