/**
 * Deterministic structure gate for the opt-in browser policy wizard catalog.
 *
 * No real browser, Neovim window, browser launch or network is used.
 *
 * @module tests.helper.browser-policy-wizard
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
} from '../../scripts/browser-policy-wizard.mjs';

export default [
  {
    name: 'browser policy catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((item) => item.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'STRESS']);
      assert.equal(new Set(CASES.map((item) => item.id)).size, CASES.length);
      let previousTier = -1;
      let previousStep = 0;
      let previousComplexity = 0;
      for (const testCase of CASES) {
        const tier = order.indexOf(testCase.tier);
        assert.ok(tier >= 0, `${testCase.id} has a known tier`);
        if (tier > previousTier) previousStep = 0;
        else {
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
    name: 'browser policy cases carry steps, checks and policy rejections',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        if (testCase.launch === 'shell') {
          assert.ok(testCase.command && testCase.shell_commands.includes(testCase.command),
            `${testCase.id} embeds its shell command`);
        } else {
          assert.ok(testCase.nvim_commands.length > 0, `${testCase.id} declares nvim commands`);
        }
      }
      assert.ok(CASES.some((item) => item.command && item.command.includes('--remote-debugging-port')),
        'CDP flag rejection is exercised');
      assert.ok(CASES.some((item) => item.command && item.command.includes('example.com')),
        'external URL rejection is exercised');
      assert.ok(CASES.some((item) => item.command && item.command.includes('cdp_port=9222')),
        'inert cdp_port rejection is exercised');
    },
  },
  {
    name: 'browser policy fixture buffers are distinct and self-contained',
    fn() {
      const rendered = CASES.map((item) => render_case_buffer(item));
      assert.equal(new Set(rendered).size, CASES.length);
      for (const [index, testCase] of CASES.entries()) {
        const text = rendered[index];
        assert.ok(text.includes(`CASE ${testCase.id}`));
        assert.ok(text.includes(testCase.check));
        assert.ok(text.includes('docs/BROWSER_POLICY_MANUAL.md'));
        for (const step of testCase.steps) assert.ok(text.includes(step));
      }
    },
  },
  {
    name: 'browser policy selector and JSONL records follow the wizard contract',
    fn() {
      assert.deepEqual(select_cases({ tier: 'T2' }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'T2').map((item) => item.id));
      assert.equal(select_cases({ resume: true },
        new Set([CASES[0].id])).length, CASES.length - 1);
      assert.throws(() => select_cases({ only: 'missing' }));
      const list = spawnSync('node', ['scripts/browser-policy-wizard.mjs', '--list'], {
        cwd: REPO_ROOT, encoding: 'utf8',
      });
      assert.equal(list.status, 0, list.stderr);
      assert.ok(list.stdout.includes('BP001-baseline-gate'));
      const dir = mkdtempSync(join(tmpdir(), 'strdl-policy-wizard-test-'));
      try {
        const file = join(dir, 'walk.jsonl');
        append_result(file, { case_id: CASES[0].id, status: 'pass' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION);
        assert.equal(record.case_id, CASES[0].id);
        assert.ok(!Number.isNaN(Date.parse(record.at)));
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
];
