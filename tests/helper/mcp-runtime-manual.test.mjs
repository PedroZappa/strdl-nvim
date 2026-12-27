/**
 * Structural gate for the opt-in MCP muted runtime wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, pure filters, result records and a deterministic terminal-free
 * CLI. The human walk itself is opt-in and documented in
 * docs/MCP_RUNTIME_MANUAL.md; no browser, MCP binary or visible window is used.
 *
 * @module tests.helper.mcp-runtime-manual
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
} from '../../scripts/mcp-runtime-manual.mjs';

/** Structural, CLI and result-helper cases for the MCP runtime wizard. */
export default [
  {
    name: 'MCP runtime catalog escalates through tiers and ends in revocation',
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'the revocation tier runs last');
    },
  },
  {
    name: 'MCP runtime cases carry steps, checks, modes and repeatable commands',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has an expected check`);
        assert.ok(testCase.shell_commands.length > 0, `${testCase.id} has shell commands`);
        const text = render_case_buffer(testCase);
        assert.ok(text.includes(`# Case: ${testCase.id}`), `${testCase.id} renders its id`);
        assert.ok(text.includes(`# Pass when: ${testCase.check}`), `${testCase.id} renders check`);
        for (const command of [...testCase.shell_commands, ...testCase.nvim_commands]) {
          assert.ok(text.includes(command), `${testCase.id} embeds ${command}`);
        }
      }
    },
  },
  {
    name: 'MCP runtime filters and result records are pure',
    fn() {
      const opts = {
        help: false, list: false, run: false, noLaunch: false,
        results: null, only: 'R003', tier: null, resume: false,
      };
      assert.equal(select_cases(opts)[0].id, 'R003-muted-evaluation');
      assert.equal(select_cases({ ...opts, only: null, tier: 'T4' })[0].id,
        'R004-explicit-failures');
      const dir = mkdtempSync(join(tmpdir(), 'strdl-rt-result-'));
      try {
        const file = join(dir, 'results.jsonl');
        append_result(file, { case_id: 'R001', status: 'pass', title: 'baseline' });
        const line = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(line.version, CHECKLIST_VERSION);
        assert.ok(line.at.includes('T'));
        assert.equal(line.case_id, 'R001');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'MCP runtime CLI --list and --help are deterministic without launching',
    fn() {
      for (const flag of ['--list', '--help']) {
        const result = spawnSync(process.execPath,
          ['scripts/mcp-runtime-manual.mjs', flag], { cwd: REPO_ROOT, encoding: 'utf8' });
        assert.equal(result.status, 0, `${flag} succeeded`);
        assert.ok(result.stdout.includes('muted') || result.stdout.includes('T1'),
          `${flag} printed catalog or help`);
      }
    },
  },
];
