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
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  GRANT_FILE_EXPR,
  REPO_ROOT,
  TIERS,
  append_result,
  passed_ids,
  render_case_buffer,
  select_cases,
  server_env_prefix,
} from '../../scripts/mcp-runtime-manual.mjs';
import {
  extract_payload,
  grant_file_from_run_dir,
  query_env,
  resolve_grant_file,
  server_command,
} from '../../scripts/mcp-runtime-query.mjs';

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
        assert.ok(text.includes(`// Case: ${testCase.id}`), `${testCase.id} renders its id`);
        assert.ok(text.includes(`// Pass when: ${testCase.check}`), `${testCase.id} renders check`);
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
    name: 'MCP runtime resume recognizes single-letter pass verdicts',
    fn() {
      // Regression: verdicts are recorded as "p", so a resume that only looked
      // for "pass" never skipped already-passed cases.
      const records = [
        { case_id: 'R001-deterministic-specs', status: 'p' },
        { case_id: 'R002-inert-default', status: 'f' },
        { case_id: 'R003-muted-evaluation', status: 'pass' },
        { case_id: 'R004-explicit-failures', status: 's' },
        { case_id: 'R005-revoke-stress', status: 'n' },
      ];
      assert.deepEqual([...passed_ids(records)],
        ['R001-deterministic-specs', 'R003-muted-evaluation']);
      const opts = {
        help: false, list: false, run: false, noLaunch: false,
        results: null, only: null, tier: null, resume: true,
      };
      assert.deepEqual(select_cases(opts, passed_ids(records)).map((item) => item.id),
        ['R002-inert-default', 'R004-explicit-failures', 'R005-revoke-stress']);
    },
  },
  {
    name: 'MCP runtime query exposes structured fields at top level',
    fn() {
      // Regression: the shell query printed the raw MCP tools/call envelope,
      // hiding `evaluated`, `audible`, `events` and error codes inside
      // `structuredContent` or a JSON text block.
      const success = extract_payload({
        structuredContent: {
          evaluated: true, audible: false, events: [{ s: 'bd' }, { s: 'sd' }],
        },
        content: [{ type: 'text', text: '{"evaluated":true,"audible":false}' }],
      });
      assert.equal(success.evaluated, true);
      assert.equal(success.audible, false);
      assert.ok(Array.isArray(success.events));
      assert.equal(success.events.length, 2);
      const failure = extract_payload({
        content: [{ type: 'text', text: '{"code":"backend_unavailable"}' }],
        isError: true,
      });
      assert.equal(failure.code, 'backend_unavailable');
    },
  },
  {
    name: 'MCP runtime query defaults to the wizard loopback endpoint',
    fn() {
      // Regression: the case step named a nonexistent STRDL_MCP_RUNTIME_ENDPOINT
      // variable and bare shell queries passed no endpoint, so strudel-mcp
      // reported `runtime_endpoint not configured` instead of checking the grant.
      const r003 = CASES.find((item) => item.id === 'R003-muted-evaluation');
      assert.ok(r003, 'R003 case exists');
      assert.ok(!r003.steps.join(' ').includes('STRDL_MCP_RUNTIME_ENDPOINT'),
        'R003 steps do not name the nonexistent STRDL_ variable');
      assert.ok(r003.steps.join(' ').includes('STRUDEL_MCP_RUNTIME_ENDPOINT'),
        'R003 steps name the real STRUDEL_ variable');
      assert.equal(query_env(undefined, undefined, {}).STRUDEL_MCP_RUNTIME_ENDPOINT,
        '127.0.0.1:43995');
      assert.equal(query_env('127.0.0.1:49001', '/tmp/grant.json', {
        STRUDEL_MCP_RUNTIME_ENDPOINT: '127.0.0.1:43995',
      }).STRUDEL_MCP_RUNTIME_ENDPOINT, '127.0.0.1:49001');
      assert.equal(query_env(undefined, '/tmp/grant.json', {})
        .STRUDEL_MCP_RUNTIME_GRANT_FILE, '/tmp/grant.json');
    },
  },
  {
    name: 'MCP runtime query uses a portable local server default or env override',
    fn() {
      // Regression: a hardcoded /home/zedro/... default broke portability.
      const source = readFileSync(
        new URL('../../scripts/mcp-runtime-query.mjs', import.meta.url), 'utf8');
      assert.ok(!source.includes('/home/'), 'no machine-specific default path');
      const fallback = server_command({});
      assert.ok(fallback.endsWith('/strudel-mcp/target/debug/strudel-mcp'),
        'default points to sibling checkout: ' + fallback);
      assert.equal(server_command({ STRDL_MCP_CONTEXT_SERVER: '/opt/strudel-mcp' }),
        '/opt/strudel-mcp', 'env override wins');
      assert.equal(server_env_prefix(undefined), '');
      assert.equal(server_env_prefix('/tmp/strudel-mcp'),
        "STRDL_MCP_CONTEXT_SERVER='/tmp/strudel-mcp' ");
      assert.equal(server_env_prefix("/tmp/a'b/strudel-mcp"),
        "STRDL_MCP_CONTEXT_SERVER='/tmp/a'\\''b/strudel-mcp' ");
      assert.ok(CASES.some((item) => item.shell_commands.some((command) =>
        command.includes('mcp-runtime-query.mjs'))),
      'query commands exist for prefix injection');
    },
  },
  {
    name: 'MCP runtime grant path follows Neovim stdpath(run) and is documented',
    fn() {
      // Regression: Neovim 0.13 stdpath("run") is $XDG_RUNTIME_DIR, while the
      // server default assumed $XDG_RUNTIME_DIR/nvim, so T3 could pass while
      // T4 failed with "cannot inspect runtime grant".
      assert.equal(grant_file_from_run_dir('/run/user/1000'),
        '/run/user/1000/strdl-mcp-runtime/grant.json');
      assert.equal(grant_file_from_run_dir('/run/user/1000/nvim'),
        '/run/user/1000/nvim/strdl-mcp-runtime/grant.json');
      assert.equal(resolve_grant_file({ STRUDEL_MCP_RUNTIME_GRANT_FILE: '/tmp/grant.json' }),
        '/tmp/grant.json');
      assert.equal(query_env(undefined, '/tmp/grant.json', {})
        .STRUDEL_MCP_RUNTIME_GRANT_FILE, '/tmp/grant.json');
      for (const id of ['R003-muted-evaluation', 'R004-explicit-failures']) {
        const testCase = CASES.find((item) => item.id === id);
        assert.ok(testCase, `${id} exists`);
        assert.ok(testCase.shell_commands.some(
          (command) => command.includes(GRANT_FILE_EXPR)),
        `${id} embeds the explicit grant-path command`);
        assert.ok(render_case_buffer(testCase).includes('stdpath("run")'),
          `${id} buffer comment names stdpath("run")`);
      }
      const r004 = CASES.find((item) => item.id === 'R004-explicit-failures');
      assert.ok(r004, 'R004 case exists');
      assert.ok(r004.steps.join(' ').includes('T3 passed but T4'),
        'R004 triages the T3-pass/T4-fail grant mismatch');
      const wizard = readFileSync(
        new URL('../../scripts/mcp-runtime-manual.mjs', import.meta.url), 'utf8');
      assert.ok(wizard.includes('STRDL_MCP_RUNTIME_MODE: testCase.mode'),
        'wizard exports the probe\'s STRDL_ mode variable');
      assert.ok(!wizard.includes('STRUDEL_MCP_RUNTIME_MODE'),
        'wizard does not export the nonexistent STRUDEL_ mode variable');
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
  {
    name: 'MCP runtime baseline specs are suite-scoped and colour-free',
    fn() {
      // Regression: `run.mjs` ignores positional arguments, so an unscoped
      // baseline command ran every helper suite; under a colour TTY the
      // colour-fragile suites then failed the deterministic baseline case.
      // The dynamic re-run is skipped inside the wizard (STRDL_MCP_WIZARD_DIR)
      // and inside nested re-runs (guard flag) to avoid unbounded recursion.
      if (process.env.STRDL_MCP_WIZARD_DIR || process.env.STRDL_MCP_RUNTIME_SPEC_NESTED) {
        return;
      }
      const baseline = CASES.find((item) => item.id === 'R001-deterministic-specs');
      assert.ok(baseline, 'baseline case exists');
      const [, helper] = baseline.shell_commands;
      assert.equal(helper,
        'STRDL_HELPER_TESTS=mcp-runtime,mcp-runtime-manual NO_COLOR=1 node tests/helper/run.mjs',
        'baseline selects only the muted runtime suites with colour disabled');
      const env = {
        ...process.env,
        NO_COLOR: '',
        FORCE_COLOR: '1',
        STRDL_MCP_RUNTIME_SPEC_NESTED: '1',
      };
      const result = spawnSync('sh', ['-c', helper],
        { cwd: REPO_ROOT, encoding: 'utf8', env });
      assert.equal(result.status, 0, 'scoped baseline passes with colour forced');
      assert.ok(result.stdout.includes('failed=0'), 'no scoped spec fails with colour forced');
    },
  },
  {
    name: 'MCP runtime verdicts advance the walk until quit',
    fn() {
      // Regression: a recorded verdict ended run_case with false, and main
      // broke out of the case loop after the first case.
      const dir = mkdtempSync(join(tmpdir(), 'strdl-rt-walk-'));
      try {
        const resultsFile = join(dir, 'results.jsonl');
        const pass = spawnSync(process.execPath,
          ['scripts/mcp-runtime-manual.mjs', '--run', '--no-launch', '--results', resultsFile],
          { cwd: REPO_ROOT, input: 'p\n'.repeat(CASES.length), encoding: 'utf8' });
        assert.equal(pass.status, 0, 'walk completes');
        const records = readFileSync(resultsFile, 'utf8').trim().split('\n')
          .map((line) => JSON.parse(line));
        assert.equal(records.length, CASES.length, 'every case is recorded');
        assert.deepEqual(records.map((item) => item.case_id),
          CASES.map((item) => item.id), 'cases advance in catalog order');
        const quitFile = join(dir, 'quit.jsonl');
        const quit = spawnSync(process.execPath,
          ['scripts/mcp-runtime-manual.mjs', '--run', '--no-launch', '--results', quitFile],
          { cwd: REPO_ROOT, input: 'q\n', encoding: 'utf8' });
        assert.equal(quit.status, 0, 'quit completes');
        assert.equal(existsSync(quitFile), false, 'quit records no verdict');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
];
