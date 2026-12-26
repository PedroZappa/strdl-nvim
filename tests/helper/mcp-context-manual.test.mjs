/**
 * Structural gate for the opt-in MCP live context wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, launch seams, pure filters, result records and a deterministic
 * terminal-free CLI. The human walk itself is opt-in and documented in
 * docs/MCP_CONTEXT_MANUAL.md; no real MCP binary or visible window is used.
 *
 * @module tests.helper.mcp-context-manual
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
  context_path_for_case,
  render_case_buffer,
  select_cases,
} from '../../scripts/mcp-context-manual.mjs';

/** Structural, CLI and result-helper cases for the MCP context wizard. */
export default [
  {
    name: 'MCP context catalog escalates through tiers and ends in stress',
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
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases inside its tier`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'the editing stress tier runs last');
      assert.ok(CASES.filter((item) => item.tier === 'STRESS').every((item) => item.complexity
        > Math.max(...CASES.filter((other) => other.tier !== 'STRESS').map((other) => other.complexity))),
      'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'MCP context cases carry steps, checks and a launch mode',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has an expected check`);
        assert.ok(['shell', 'nvim'].includes(testCase.launch), `${testCase.id} has a launch mode`);
        if (testCase.launch === 'shell') {
          assert.ok(testCase.command.length > 0, `${testCase.id} has a repeatable command`);
          assert.equal(testCase.mode, null, `${testCase.id} has no probe mode`);
        } else {
          assert.equal(testCase.command, null, `${testCase.id} opens Neovim instead`);
          assert.ok(testCase.mode && testCase.mode.length > 0,
            `${testCase.id} declares a probe mode`);
        }
      }
      assert.equal(CASES.find((item) => item.badContext)?.id, 'C002-inert-default',
        'only the inert case uses a bad snapshot path');
      assert.equal(CASES.find((item) => (item.command || '').includes('MODE=stale'))?.id,
        'C004-stale-snapshot', 'the stale failure case sets the stale probe mode');
    },
  },
  {
    name: 'MCP context buffers carry steps, check and repeatable commands',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase, '/tmp/strdl-context.json');
        assert.ok(text.includes(`# Case: ${testCase.id}`), `${testCase.id} names the case`);
        assert.ok(text.includes(`# Pass when: ${testCase.check}`), `${testCase.id} embeds the check`);
        assert.ok(text.includes('DO THESE STEPS:'), `${testCase.id} embeds numbered steps`);
        for (const command of [...testCase.shell_commands, ...testCase.nvim_commands]) {
          assert.ok(text.includes(command), `${testCase.id} embeds ${command}`);
        }
      }
    },
  },
  {
    name: 'MCP context filters, path resolution and result records are pure',
    fn() {
      const opts = {
        help: false, list: false, run: false, noLaunch: false,
        results: null, only: 'C003', tier: null, resume: false,
      };
      const selected = select_cases(opts);
      assert.equal(selected.length, 1);
      assert.equal(selected[0].id, 'C003-live-snapshot');
      const byTier = select_cases({ ...opts, only: null, tier: 'T4' });
      assert.equal(byTier[0].id, 'C004-stale-snapshot');
      assert.equal(context_path_for_case(CASES[1], '/tmp/real.json', '/tmp/work'),
        '/tmp/work/strdl-mcp-context.json', 'badContext case never uses a real path');
      const dir = mkdtempSync(join(tmpdir(), 'strdl-ctx-result-'));
      try {
        const file = join(dir, 'results.jsonl');
        append_result(file, { case_id: 'C001', status: 'pass', title: 'baseline' });
        const line = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(line.version, CHECKLIST_VERSION);
        assert.ok(line.at.includes('T'));
        assert.equal(line.case_id, 'C001');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'MCP context CLI --list and --help are deterministic without launching',
    fn() {
      for (const flag of ['--list', '--help']) {
        const result = spawnSync(process.execPath,
          ['scripts/mcp-context-manual.mjs', flag], { cwd: REPO_ROOT, encoding: 'utf8' });
        assert.equal(result.status, 0, `${flag} succeeded`);
        assert.ok(result.stdout.includes('MCP') || result.stdout.includes('T1'),
          `${flag} printed catalog or help`);
      }
    },
  },
];
