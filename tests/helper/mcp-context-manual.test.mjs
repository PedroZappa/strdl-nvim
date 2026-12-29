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
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  context_path_for_case,
  passed_ids,
  render_case_buffer,
  select_cases,
  with_context_file,
} from '../../scripts/mcp-context-manual.mjs';
import { extract_resource } from '../../scripts/mcp-context-query.mjs';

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
        assert.ok(text.includes(`// Case: ${testCase.id}`), `${testCase.id} names the case`);
        assert.ok(text.includes(`// Pass when: ${testCase.check}`),
          `${testCase.id} embeds the check`);
        assert.ok(text.includes('// DO THESE STEPS:'), `${testCase.id} embeds numbered steps`);
        for (const command of [...testCase.shell_commands, ...testCase.nvim_commands]) {
          assert.ok(text.includes(command), `${testCase.id} embeds ${command}`);
        }
        for (const line of text.split('\n')) {
          assert.ok(line === '' || line.startsWith('//') || line.startsWith('--'),
            `${testCase.id} keeps every instruction line commented for the LSP: ${line}`);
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
    name: 'MCP context resume recognizes single-letter pass verdicts',
    fn() {
      // Regression: verdicts are recorded as "p", so a resume that only looked
      // for "pass" never skipped already-passed cases.
      assert.deepEqual([...passed_ids([
        { case_id: 'C001-deterministic-writer', status: 'p' },
        { case_id: 'C002-inert-default', status: 'f' },
        { case_id: 'C003-live-snapshot', status: 'pass' },
        { case_id: 'C004-stale-snapshot', status: 's' },
      ])], ['C001-deterministic-writer', 'C003-live-snapshot']);
    },
  },
  {
    name: 'MCP context printed shell commands embed the snapshot path',
    fn() {
      // Regression: "$STRUDEL_MCP_CONTEXT_FILE" is only set in wizard child
      // processes, so copied SH lines expanded to an empty path in a terminal.
      const cmd = 'node scripts/mcp-context-query.mjs strudel://session/buffer "$STRUDEL_MCP_CONTEXT_FILE"';
      assert.ok(CASES.some((item) => item.shell_commands.includes(cmd)));
      assert.equal(with_context_file(cmd, '/tmp/strdl-context.json'),
        "node scripts/mcp-context-query.mjs strudel://session/buffer '/tmp/strdl-context.json'");
      assert.ok(with_context_file(cmd, "/tmp/a'b.json").includes("'/tmp/a'\\''b.json'"));
    },
  },
  {
    name: 'MCP context query unwraps the session resource and is portable',
    fn() {
      // Regression: pattern_excerpt was nested inside contents[0].text, and
      // C003 wrongly expected source=editor-context on the buffer resource.
      const payload = extract_resource({
        contents: [{ uri: 'strudel://session/buffer', mimeType: 'application/json',
          text: JSON.stringify({
          uri: 'file:///pattern.strdl',
          cursor: { line: 0, utf16_column: 2 },
          pattern_excerpt: 's("bd sd")',
          resource: 'strudel://session/buffer',
        }) }],
      });
      assert.equal(payload.pattern_excerpt, 's("bd sd")');
      assert.deepEqual(payload.cursor, { line: 0, utf16_column: 2 });
      assert.equal(payload.resource, 'strudel://session/buffer');
      const source = readFileSync(
        new URL('../../scripts/mcp-context-query.mjs', import.meta.url), 'utf8');
      assert.ok(!source.includes('/home/'), 'no machine-specific default binary path');
      const c003 = CASES.find((item) => item.id === 'C003-live-snapshot');
      assert.ok(c003, 'C003 case exists');
      assert.ok(c003.steps.join(' ').includes('resource=strudel://session/buffer'));
      assert.ok(!c003.steps.join(' ').includes('source=editor-context'));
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
  {
    name: 'MCP context verdicts advance the walk until quit',
    fn() {
      // Regression: a recorded verdict ended run_case with false, and main
      // broke out of the case loop after the first case.
      const dir = mkdtempSync(join(tmpdir(), 'strdl-ctx-walk-'));
      try {
        const resultsFile = join(dir, 'results.jsonl');
        const pass = spawnSync(process.execPath,
          ['scripts/mcp-context-manual.mjs', '--run', '--no-launch', '--results', resultsFile],
          { cwd: REPO_ROOT, input: 'p\n'.repeat(CASES.length), encoding: 'utf8' });
        assert.equal(pass.status, 0, 'walk completes');
        const records = readFileSync(resultsFile, 'utf8').trim().split('\n')
          .map((line) => JSON.parse(line));
        assert.equal(records.length, CASES.length, 'every case is recorded');
        assert.deepEqual(records.map((item) => item.case_id),
          CASES.map((item) => item.id), 'cases advance in catalog order');
        const quitFile = join(dir, 'quit.jsonl');
        const quit = spawnSync(process.execPath,
          ['scripts/mcp-context-manual.mjs', '--run', '--no-launch', '--results', quitFile],
          { cwd: REPO_ROOT, input: 'q\n', encoding: 'utf8' });
        assert.equal(quit.status, 0, 'quit completes');
        assert.equal(existsSync(quitFile), false, 'quit records no verdict');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'context probe starts the heartbeat writer and cleans up on exit',
    fn() {
      const probe = readFileSync(
        new URL('../../tests/integration/context_probe.lua', import.meta.url), 'utf8');
      const write = probe.slice(probe.indexOf('local function probe_write'),
        probe.indexOf('local function probe_stale'));
      assert.ok(write.includes('writer.start()'),
        'mode=write starts autocmds and the 15-second heartbeat');
      assert.ok(write.includes("'VimLeavePre'") && write.includes('writer.stop()'),
        'VimLeavePre removes the snapshot on exit');
    },
  },
];
