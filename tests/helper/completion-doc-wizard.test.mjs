/**
 * Structural gate for the opt-in duplicate completion-doc diagnostic wizard.
 *
 * Checks tier/step/complexity escalation, probe Lua inventory, case buffers,
 * pure selection, catalog/menu/Make agreement and a deterministic terminal-free
 * CLI. The human walk itself is opt-in and documented in
 * docs/COMPLETION_DOC_MANUAL.md; no real Neovim window, LSP server, network or
 * install is used here.
 *
 * @module tests.helper.completion-doc-wizard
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
  doc_probe_lua,
  render_case_buffer,
  select_cases,
} from '../../scripts/completion-doc-wizard.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'completion-doc catalog escalates through tiers and ends in stress',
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
      assert.ok(CASES.some((item) => item.id.includes('pianoroll')),
        'catalog covers the reported pianoroll() case');
    },
  },
  {
    name: 'completion-doc probe inventories floats and supports A/B isolation',
    fn() {
      const lua = doc_probe_lua();
      assert.ok(lua.includes('nvim_list_wins()'), 'probe enumerates all windows');
      assert.ok(lua.includes('nvim_win_get_config(win)'), 'probe reports popup config');
      assert.ok(lua.includes('pumvisible = vim.fn.pumvisible()'), 'probe reports popup visibility');
      assert.ok(lua.includes('complete_info('), 'probe reports completion state');
      assert.ok(lua.includes('vim.lsp.get_clients()'), 'probe reports LSP clients');
      assert.ok(lua.includes('STRDL_DOC_PROBE_OUT'), 'probe writes to a stable output path');
      assert.ok(lua.includes('"StrdlDocProbe"') && lua.includes('"StrdlDocClose"'),
        'probe installs dump and close commands');
    },
  },
  {
    name: 'completion-doc buffers carry commented steps and probe commands',
    fn() {
      const probePath = '/tmp/opencode/strdl-doc-probe.lua';
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase, probePath);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} appears in its buffer`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} embeds its check`);
        assert.ok(text.includes('docs/COMPLETION_DOC_MANUAL.md'), `${testCase.id} links the manual`);
        for (const line of text.split('\n')) {
          const trimmed = line.trim();
          if (trimmed === '' || trimmed.startsWith('//')) continue;
          assert.ok(testCase.lines.includes(line),
            `${testCase.id} has no uncommented instruction line: ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.split('\n').some((line) =>
            line.includes(step) && line.trim().startsWith('//')),
          `${testCase.id} comments out step: ${step}`);
        }
        if (testCase.launch === 'nvim') {
          assert.equal(testCase.nvim_commands[0], ':lua dofile("__PROBE__")',
            `${testCase.id} sources the probe first`);
          assert.ok(text.includes(`:lua dofile("${probePath}")`),
            `${testCase.id} substitutes the probe path`);
        }
      }
    },
  },
  {
    name: 'menu catalog and Makefile alias expose completion-doc-wizard',
    fn() {
      const menu = readFileSync(join(REPO_ROOT, 'scripts/menu.mjs'), 'utf8');
      const makefile = readFileSync(join(REPO_ROOT, 'Makefile'), 'utf8');
      assert.ok(menu.includes("makeEntry('completion-doc-wizard'")
        && menu.includes("'scripts/completion-doc-wizard.mjs', '--run'"),
      'menu.mjs registers the diagnostic wizard');
      assert.ok(makefile.includes('completion-doc-wizard: ; @node scripts/menu.mjs --menu wizards --select $@'),
        'Makefile exposes the hidden alias');
      assert.ok(makefile.includes('completion-doc-wizard \\\n'),
        'Makefile declares the alias in .PHONY');
    },
  },
  {
    name: 'completion-doc selectors and result records follow the wizard contract',
    fn() {
      const all = selectCases({});
      assert.equal(all.length, CASES.length, 'default selector returns the whole catalog');
      const one = selectCases({ only: 'D004' });
      assert.equal(one.length, 1);
      assert.equal(one[0].id, 'D004-pianoroll-call-paren');
      const tier = selectCases({ tier: 'T4' });
      assert.equal(tier.length, 2);
      assert.ok(tier.every((item) => CASES.find((entry) => entry.id === item.id)?.tier === 'T4'));
      assert.equal(selectCases({ resume: true }, new Set([one[0].id]))
        .map((item) => item.id).includes(one[0].id), false, 'resume drops passed cases');
      const dir = mkdtempSync(join(tmpdir(), 'strdl-doc-wizard-test-'));
      try {
        const file = join(dir, 'result.jsonl');
        append_result(file, { case_id: one[0].id, status: 'fail', note: 'two floats' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION);
        assert.ok(/^\d{4}-\d\d-\d\dT/.test(record.at), 'result carries an ISO timestamp');
        assert.equal(record.case_id, one[0].id);
        assert.equal(record.status, 'fail');
        assert.ok(record.note.includes('two floats'));
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'completion-doc call-paren cases trigger signature help, not only completion',
    fn() {
      // Regression: D002 instructed only <C-space>/<C-x><C-o>, which opens
      // completion items and produces 0 floats for bare note( on LSP 1.9.4,
      // so the operator recorded a false plugin failure.
      const d002 = CASES.find((item) => item.id === 'D002-window-inventory');
      assert.ok(d002, 'D002 exists');
      assert.ok(d002.nvim_commands.includes('<C-s>'), 'D002 requests signature help');
      assert.ok(d002.steps.join(' ').includes('<leader>si'),
        'D002 offers a terminal-safe normal-mode alternative');
      assert.ok(d002.steps.join(' ').includes('no signature help for bare note('),
        'D002 documents the expected 0-float baseline');
      assert.ok(d002.check.includes('0 floats is expected'),
        'D002 check states that 0 floats passes');
      for (const id of ['D003-gain-call-paren', 'D004-pianoroll-call-paren',
        'D006-stacked-visual-statement', 'D007-disable-widget-options',
        'D008-disable-all-completion', 'D009-rapid-mixed-typing']) {
        const testCase = CASES.find((item) => item.id === id);
        assert.ok(testCase, `${id} exists`);
        assert.ok(testCase.nvim_commands.includes('<C-s>'),
          `${id} includes the signature-help trigger`);
      }
      const manual = readFileSync(join(REPO_ROOT, 'docs/COMPLETION_DOC_MANUAL.md'), 'utf8');
      assert.ok(manual.includes('press `<C-s>` (or `<leader>si`)'),
        'manual distinguishes signature help from completion');
      assert.ok(manual.includes('No float on bare `note(` in D002'),
        'manual triages the D002 baseline');
    },
  },
  {
    name: 'completion-doc CLI list and help are deterministic without a terminal',
    fn() {
      const script = join(REPO_ROOT, 'scripts/completion-doc-wizard.mjs');
      const list = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' });
      assert.equal(list.status, 0, '--list exits successfully');
      assert.ok(list.stdout.includes('D004-pianoroll-call-paren'), '--list shows the reported case');
      assert.ok(list.stdout.includes('STRESS'), '--list shows the stress tier');
      assert.equal(spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }).stdout,
        list.stdout, '--list is deterministic');
      const help = spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' });
      assert.equal(help.status, 0, '--help exits successfully');
      assert.ok(help.stdout.includes('--no-launch'), '--help lists standard flags');
      assert.ok(help.stdout.includes('[r]elaunch'), '--help lists relaunch');
    },
  },
];
