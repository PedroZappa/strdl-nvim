/**
 * Structural gate for the opt-in Hydra visual wizard catalog.
 *
 * Checks tier/step/complexity escalation, case completeness, rendered buffer
 * contents, launch seams, filters, result records and a deterministic
 * terminal-free CLI. The human walk itself is opt-in and documented in
 * docs/HYDRA_VISUAL_MANUAL.md; no real browser, terminal image, network or
 * visible window is involved here.
 *
 * @module tests.helper.hydra-visual-manual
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
} from '../../scripts/hydra-visual-manual.mjs';

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<{id: string}>}
 */
const selectCases = /** @type {function(object=, object=): Array<{id: string}>} */ (/** @type {unknown} */ (select_cases));


/** Structural, CLI and result-helper cases for the Hydra visual wizard. */
export default [
  {
    name: 'Hydra visual catalog escalates through tiers and ends in stress',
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'the live redraw tier runs last');
      assert.ok(CASES.filter((item) => item.tier === 'STRESS').every((item) => item.complexity
        > Math.max(...CASES.filter((other) => other.tier !== 'STRESS').map((other) => other.complexity))),
      'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'Hydra visual cases carry steps, checks and a launch mode',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has source lines`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has an expected check`);
        assert.ok(['shell', 'nvim'].includes(testCase.launch), `${testCase.id} has a launch mode`);
        if (testCase.launch === 'shell') {
          assert.ok(testCase.command && testCase.command.startsWith('make '),
            `${testCase.id} has a repeatable opt-in command`);
          assert.equal(testCase.mode, null, `${testCase.id} has no render mode`);
        } else {
          assert.equal(testCase.command, null, `${testCase.id} opens Neovim instead`);
          assert.ok(testCase.mode && testCase.mode.length > 0,
            `${testCase.id} declares a render mode`);
        }
      }
    },
  },
  {
    name: 'Hydra visual case buffers are distinct and self-contained',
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
        assert.ok(text.includes('docs/HYDRA_VISUAL_MANUAL.md'), `${testCase.id} names the procedure`);
        const rerun = testCase.launch === 'nvim'
          ? `--only H001,${testCase.id} --run`
          : `--only ${testCase.id} --run`;
        assert.ok(text.includes(rerun), `${testCase.id} has a focused rerun: ${rerun}`);
        assert.ok(text.includes('HYDRA ANCHOR'), `${testCase.id} marks the render anchor`);
        assert.ok(text.includes('osc(10, 0.1, 1.2).out(o0)'), `${testCase.id} has a Hydra source line`);
        for (const command of testCase.shell_commands || []) {
          assert.ok(text.includes(`shell (separate terminal, not Neovim): ${command}`),
            `${testCase.id} labels shell command as external: ${command}`);
        }
        for (const command of testCase.nvim_commands || []) {
          assert.ok(text.includes(`nvim:  ${command}`),
            `${testCase.id} embeds Neovim command: ${command}`);
        }
      }
    },
  },
  {
    name: 'Hydra visual Neovim cases lead with their in-editor commands',
    fn() {
      const nvimCases = CASES.filter((item) => item.launch === 'nvim');
      assert.ok(nvimCases.length > 0, 'at least one case opens Neovim');
      for (const testCase of nvimCases) {
        const lines = render_case_buffer(testCase).split('\n');
        assert.equal(lines[0], '// Commands (run in order):',
          `${testCase.id} opens with the ordered commands`);
        const commandCount = (testCase.shell_commands || []).length
          + (testCase.nvim_commands || []).length;
        for (const command of testCase.nvim_commands || []) {
          assert.ok(lines.slice(0, commandCount + 3).some((line) => line.includes(command)),
            `${testCase.id} shows ${command} at the top`);
        }
        assert.ok(lines.findIndex((line) => line === testCase.lines[0]) > commandCount,
          `${testCase.id} lists commands before the Strudel source`);
        assert.ok((testCase.nvim_commands || []).some((command) => command.includes(
          ':luafile tests/integration/hydra_visual_render.lua',
        )), `${testCase.id} can load the real-frame probe`);
      }
    },
  },
  {
    name: 'Hydra visual wizard passes real frames and render mode to the session',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/hydra-visual-manual.mjs'), 'utf8');
      assert.ok(source.includes('STRDL_SESSION_FILE: file'),
        'the generated case path is exported to the dev session');
      assert.ok(source.includes('STRDL_HYDRA_MANIFEST: manifest'),
        'the real-frame manifest is exported to the dev session');
      assert.ok(source.includes('STRDL_HYDRA_RENDER_MODE:'),
        'the case render mode is exported to the dev session');
      assert.ok(source.includes('STRDL_HYDRA_FRAME_DIR: workDir'),
        'the shell capture command writes frames into the wizard work directory');
      assert.ok(source.includes("['scripts/dev-session.sh']"),
        'the wizard delegates to the dev session');
      const probe = readFileSync(join(REPO_ROOT, 'tests/integration/hydra_visual_render.lua'), 'utf8');
      assert.ok(probe.includes("require('strdl.visual.native_img')"),
        'the probe uses the shipped native image backend');
      assert.ok(probe.includes("os.getenv('STRDL_HYDRA_MANIFEST')"),
        'the probe reads only the local frame manifest');
      assert.ok(probe.includes('native.status()'),
        'the probe reports renderer outcomes for failure triage');
      assert.ok(probe.includes('nvim_buf_set_lines(bufnr, row, row, false'),
        'the edit probe inserts a line directly above the anchor');
      assert.ok(probe.includes('anchor_row %d->%d'),
        'the edit probe prints the expected anchor movement');
    },
  },
  {
    name: 'Hydra visual filters select cases by id, tier and prior pass',
    fn() {
      assert.equal(selectCases({}).length, CASES.length, 'no filter selects every case');
      assert.deepEqual(selectCases({ tier: 'T1' }).map((item) => item.id),
        ['H001-real-capture', 'H002-baseline'], 'the capture tier selects its cases in order');
      assert.deepEqual(selectCases({ only: 'H004' }).map((item) => item.id),
        ['H004-one-frame'], 'id substring filter works');
      assert.deepEqual(selectCases({ only: 'H001,H004' }).map((item) => item.id),
        ['H001-real-capture', 'H004-one-frame'],
        'comma-separated rerun ids keep catalog order and capture first');
      assert.deepEqual(selectCases({ resume: true }, new Set(['H001-real-capture']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id),
      'resume skips a previously passed case');
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/,
        'an empty filter fails loudly');
    },
  },
  {
    name: 'Hydra visual result records carry version, time and verdict',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-hydra-manual-'));
      try {
        const file = join(dir, 'result.jsonl');
        append_result(file, { case_id: 'H001-real-capture', status: 'skip', note: 'no Kitty terminal' });
        const record = JSON.parse(readFileSync(file, 'utf8').trim());
        assert.equal(record.version, CHECKLIST_VERSION, 'version is stamped');
        assert.ok(!Number.isNaN(Date.parse(record.at)), 'timestamp is ISO formatted');
        assert.equal(record.case_id, 'H001-real-capture', 'case id is recorded');
        assert.equal(record.status, 'skip', 'verdict is recorded');
        assert.equal(record.note, 'no Kitty terminal', 'environment reason is recorded');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'Hydra visual CLI is deterministic and needs no terminal',
    fn() {
      const script = join(REPO_ROOT, 'scripts', 'hydra-visual-manual.mjs');
      const env = { ...process.env, NO_COLOR: '1', STRDL_NO_COLOR: '' };
      const list = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(list.status, 0, '--list exits successfully');
      assert.ok(list.stdout.includes('H001-real-capture'), '--list shows the first case');
      assert.ok(list.stdout.includes('STRESS'), '--list shows the stress tier');
      const again = spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8', env });
      assert.equal(again.stdout, list.stdout, '--list is deterministic');
      const help = spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8', env });
      assert.equal(help.status, 0, '--help exits successfully');
      assert.ok(help.stdout.includes('--no-launch'), '--help lists standard flags');
      assert.ok(help.stdout.includes('[r]elaunch'), '--help lists relaunch');
    },
  },
  {
    name: 'baseline snapshots PNG bytes before the helper unlinks replaced frames',
    fn() {
      const source = readFileSync(
        new URL('../integration/visual_engine_baseline.mjs', import.meta.url), 'utf8');
      const handler = source.slice(source.indexOf("envelope.event === 'visual_image'"));
      assert.ok(handler.includes('readFileSync(filePath)'),
        'visual_image handler snapshots PNG bytes on arrival');
      assert.ok(handler.includes('png,'), 'snapshot bytes are retained in the manifest');
    },
  },
  {
    name: 'clear commands resolve the real buffer instead of literal 0',
    fn() {
      for (const id of ['H007-edit-cleanup', 'H009-background']) {
        const testCase = CASES.find((item) => item.id === id);
        assert.ok(testCase, `${id} exists`);
        const commands = testCase.nvim_commands || [];
        const clear = commands.find((command) => command.includes('clear('));
        assert.ok(clear && clear.includes('vim.api.nvim_get_current_buf()'),
          `${id} clears the current buffer's placement`);
        assert.ok(!/clear\(0,/.test(clear || ''), `${id} does not pass literal 0 as bufnr`);
      }
    },
  },
];
