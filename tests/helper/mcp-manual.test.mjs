/**
 * Structural gate for the opt-in MCP client wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, launch seams, filters, result records and a deterministic
 * terminal-free CLI. The human walk itself is opt-in and documented in
 * docs/MCP_MANUAL.md; no real MCP binary, network or visible window is used
 * here.
 *
 * @module tests.helper.mcp-manual
 */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  PLACEHOLDER_COMMAND,
  REPO_ROOT,
  TIERS,
  append_result,
  command_for_case,
  render_case_buffer,
  select_cases,
} from '../../scripts/mcp-manual.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));


/** Structural, CLI and result-helper cases for the MCP client wizard. */
export default [
  {
    name: 'MCP client catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((tier) => tier.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'T4', 'T5', 'STRESS']);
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'the concurrency tier runs last');
      assert.ok(CASES.filter((item) => item.tier === 'STRESS').every((item) => item.complexity
        > Math.max(...CASES.filter((other) => other.tier !== 'STRESS').map((other) => other.complexity))),
      'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'MCP client cases carry steps, checks and a launch mode',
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
      const bad = CASES.find((item) => item.badCommand);
      assert.equal(bad?.id, 'M008-bad-command', 'only the bad-command case uses a fake path');
      const doc = CASES.find((item) => item.mode === 'doc');
      assert.equal(doc?.id, 'M011-mcp-doc', 'the guide-doc case has a doc probe mode');
      assert.ok((doc?.nvim_commands || []).some((command) =>
        command.includes(':StrdlMcpDoc ')), 'the guide-doc case exercises :StrdlMcpDoc');
    },
  },
  {
    name: 'MCP client case buffers are distinct and self-contained',
    fn() {
      const rendered = CASES.map((testCase) => render_case_buffer(testCase));
      assert.equal(new Set(rendered).size, CASES.length, 'each case has its own buffer');
      for (const [index, testCase] of CASES.entries()) {
        const text = rendered[index];
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(testCase.title), `${testCase.id} title is shown`);
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} step is shown: ${step}`);
        }
        assert.ok(text.includes(`Check: ${testCase.check}`), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/MCP_MANUAL.md'), `${testCase.id} names the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} has a focused rerun`);
        assert.ok(text.includes('MCP CLIENT PROBE'), `${testCase.id} marks the probe boundary`);
        assert.ok(text.includes(testCase.lines[0]), `${testCase.id} has a Strudel source line`);
        for (const command of testCase.shell_commands || []) {
          assert.ok(text.includes(`shell (separate terminal, not Neovim): ${command}`),
            `${testCase.id} labels shell command as external: ${command}`);
        }
        for (const command of testCase.nvim_commands || []) {
          const expected = command.replace(
            'tests/integration/mcp_probe.lua',
            join(REPO_ROOT, 'tests/integration/mcp_probe.lua'),
          );
          assert.ok(text.includes(`nvim:  ${expected}`),
            `${testCase.id} embeds an absolute Neovim command: ${expected}`);
        }
      }
    },
  },
  {
    name: 'MCP client Neovim cases lead with their in-editor commands',
    fn() {
      const nvimCases = CASES.filter((item) => item.launch === 'nvim');
      assert.ok(nvimCases.length > 0, 'at least one case opens Neovim');
      for (const testCase of nvimCases) {
        const lines = render_case_buffer(testCase).split('\n');
        const renderedText = lines.join('\n');
        assert.equal(lines[0], '// Commands (run in order):',
          `${testCase.id} opens with the ordered commands`);
        const commandCount = (testCase.shell_commands || []).length
          + (testCase.nvim_commands || []).length;
        for (const command of testCase.nvim_commands || []) {
          const expected = command.replace(
            'tests/integration/mcp_probe.lua',
            join(REPO_ROOT, 'tests/integration/mcp_probe.lua'),
          );
          assert.ok(lines.slice(0, commandCount + 3).some((line) => line.includes(expected)),
            `${testCase.id} shows ${expected} at the top`);
        }
        assert.ok(lines.findIndex((line) => line === testCase.lines[0]) > commandCount,
          `${testCase.id} lists commands before the Strudel source`);
        assert.ok((testCase.nvim_commands || []).some((command) => command.includes(
          ':luafile tests/integration/mcp_probe.lua',
        )), `${testCase.id} declares the real-client probe`);
        assert.ok(renderedText.includes(join(REPO_ROOT, 'tests/integration/mcp_probe.lua')),
          `${testCase.id} prints an absolute probe path`);
      }
    },
  },
  {
    name: 'MCP client wizard passes command and mode to the session',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/mcp-manual.mjs'), 'utf8');
      assert.ok(source.includes('STRDL_SESSION_FILE: file'),
        'the generated case path is exported to the dev session');
      assert.ok(source.includes('STRDL_ROOT: REPO_ROOT'),
        'the repository root is exported so the probe is path-independent');
      assert.ok(source.includes('STRDL_MCP_COMMAND: mcpCommand'),
        'the selected server command is exported to the dev session');
      assert.ok(source.includes('STRDL_MCP_MODE: testCase.mode'),
        'the case probe mode is exported to the dev session');
      assert.ok(source.includes("['scripts/dev-session.sh']"),
        'the wizard delegates to the dev session');
      assert.ok(source.includes('command_for_case(testCase, process.env.STRDL_MCP_COMMAND'),
        'the wizard resolves the command through the pure helper');
      const probe = readFileSync(join(REPO_ROOT, 'tests/integration/mcp_probe.lua'), 'utf8');
      assert.ok(probe.includes("require('strdl.mcp')"),
        'the probe uses the shipped MCP client');
      assert.ok(probe.includes("os.getenv('STRDL_MCP_COMMAND')"),
        'the probe reads only the local server path from the environment');
      assert.ok(probe.includes('MCP_WALK mode='),
        'the probe prints bounded verdict lines for the operator');
      assert.ok(probe.includes("'MCP_WALK mode=' .. mode .. ' ok=false reason=no_command'"),
        'the no-command observation reports the requested mode');
      assert.ok(probe.includes('source = \'note("c3"\''),
        'the invalid-source case uses a real syntax error, not an unknown name');
      assert.ok(!probe.includes("require('strdl.runtime')"),
        'the probe never starts the audio runtime');
    },
  },
  {
    name: 'MCP client command resolution keeps inert cases runnable',
    fn() {
      const status = CASES.find((item) => item.id === 'M002-inert-setup');
      const lookup = CASES.find((item) => item.id === 'M003-real-lookup');
      const bad = CASES.find((item) => item.id === 'M008-bad-command');
      if (!status || !lookup || !bad) {
        throw new Error('MCP manual catalog is missing a required case');
      }
      assert.equal(command_for_case(status, ''), PLACEHOLDER_COMMAND,
        'the inert status case runs without a local binary');
      assert.equal(command_for_case(status, '/real/strudel-mcp'), '/real/strudel-mcp',
        'the status case still uses a configured path when present');
      assert.equal(command_for_case(lookup, ''), '',
        'real calls stay empty without a configured binary');
      assert.equal(command_for_case(lookup, '/real/strudel-mcp'), '/real/strudel-mcp',
        'real calls use the configured path');
      assert.equal(command_for_case(bad, '/real/strudel-mcp'), PLACEHOLDER_COMMAND,
        'the bad-command case never uses a real path');
    },
  },
  {
    name: 'MCP client filters select cases by id, tier and prior pass',
    fn() {
      assert.equal(selectCases({}).length, CASES.length, 'no filter selects every case');
      assert.deepEqual(selectCases({ tier: 'T1' }).map((item) => item.id),
        ['M001-deterministic-baseline', 'M002-inert-setup'],
        'the baseline tier selects its cases in order');
      assert.deepEqual(selectCases({ only: 'M005' }).map((item) => item.id),
        ['M005-real-inspect'], 'id substring filter works');
      assert.deepEqual(selectCases({ resume: true }, new Set(['M001-deterministic-baseline']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id),
      'resume skips a previously passed case');
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/,
        'an empty filter fails loudly');
    },
  },
  {
    name: 'MCP client result records carry version, time and verdict',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-mcp-manual-'));
      try {
        const file = join(dir, 'result.jsonl');
        append_result(file, { case_id: 'M008-bad-command', status: 'skip', note: 'no local binary' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION, 'version is stamped');
        assert.ok(!Number.isNaN(Date.parse(record.at)), 'timestamp is ISO formatted');
        assert.equal(record.case_id, 'M008-bad-command', 'case id is recorded');
        assert.equal(record.status, 'skip', 'verdict is recorded');
        assert.equal(record.note, 'no local binary', 'environment reason is recorded');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'MCP client CLI is deterministic and needs no terminal',
    fn() {
      const script = join(REPO_ROOT, 'scripts', 'mcp-manual.mjs');
      const env = { ...process.env, NO_COLOR: '1', STRDL_NO_COLOR: '' };
      const list = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(list.status, 0, '--list exits successfully');
      assert.ok(list.stdout.includes('M001-deterministic-baseline'), '--list shows the first case');
      assert.ok(list.stdout.includes('STRESS'), '--list shows the stress tier');
      const again = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(again.stdout, list.stdout, '--list is deterministic');
      const help = spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8', env });
      assert.equal(help.status, 0, '--help exits successfully');
      assert.ok(help.stdout.includes('--no-launch'), '--help lists standard flags');
      assert.ok(help.stdout.includes('[r]elaunch'), '--help lists relaunch');
    },
  },
];
