/**
 * Deterministic specs for audio consent in opt-in wizard sessions.
 *
 * Checks that `scripts/visual-session.sh` grants per-session audio consent by
 * default, keeps its opening evaluation refresh-only, and honours
 * STRDL_VISUAL_AUDIO=0. Also checks that the baseline cases whose checks need
 * no playing set carry `no_audio` so their launchers opt out. Generated init
 * files are produced with a fake Neovim executable; no real editor, helper,
 * browser, visible window, network or telemetry is involved.
 *
 * @module tests.helper.visual-session-audio
 */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { CASES as animateCases } from '../../scripts/animate-parity.mjs';
import { CASES as pianorollCases } from '../../scripts/pianoroll-parity.mjs';
import { CASES as pitchwheelCases } from '../../scripts/pitchwheel-parity.mjs';
import { CASES as punchcardCases } from '../../scripts/punchcard-parity.mjs';
import { CASES as scopeCases } from '../../scripts/scope-parity.mjs';
import { CASES as spectrumCases } from '../../scripts/spectrum-parity.mjs';
import { CASES as spiralCases } from '../../scripts/spiral-parity.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const SESSION = join(ROOT, 'scripts', 'visual-session.sh');

/**
 * Generate a session init file with a fake Neovim executable.
 *
 * Runs the real launcher with NVIM pointing at a tiny script that copies the
 * `-u` init path to a known location, so the expanded heredoc can be asserted
 * without launching an editor. The script's prerequisite checks still run.
 *
 * @param {string} audio - Value exported as STRDL_VISUAL_AUDIO.
 * @returns {string} The generated init.lua source.
 */
function generated_init(audio) {
  const dir = mkdtempSync(join(tmpdir(), 'strdl-audio-init-'));
  const fakeNvim = join(dir, 'fake-nvim');
  const output = join(dir, 'init.lua');
  writeFileSync(fakeNvim, [
    '#!/bin/sh',
    'while [ "$#" -gt 0 ]; do',
    '  if [ "$1" = "-u" ]; then cp "$2" "$OUT"; exit 0; fi',
    '  shift',
    'done',
  ].join('\n'));
  spawnSync('chmod', ['+x', fakeNvim]);
  const result = spawnSync('sh', [SESSION], {
    env: {
      ...process.env,
      NVIM: fakeNvim,
      OUT: output,
      XDG_STATE_HOME: join(dir, 'state'),
      STRDL_SESSION_SKIP_PREREQS: '1',
      STRDL_VISUAL_AUDIO: audio,
    },
    encoding: 'utf8',
  });
  assert.equal(result.status, 0, result.stderr);
  return readFileSync(output, 'utf8');
}

/** Audio consent defaults, opt-out and baseline-case coverage. */
export default [
  {
    name: 'visual session grants audio by default and keeps the opening eval refresh-only',
    fn() {
      const source = readFileSync(SESSION, 'utf8');
      assert.ok(source.includes('audio=${STRDL_VISUAL_AUDIO:-1}'), 'audio defaults to on');
      assert.ok(source.includes('strdl.grant_autoplay('), 'the session grants consent');
      assert.ok(source.includes('autostart = false'), 'the opening eval never starts a set');
      assert.ok(source.includes('if not grant_audio then'), 'a no-grant path exists');

      assert.ok(source.includes("vim.g.mapleader = ' '"), 'launcher configures a Space leader');
      const init = generated_init('1');
      assert.ok(init.includes("vim.g.mapleader = ' '"), 'generated init uses Space as <leader>');
      assert.ok(init.includes('<leader> is Space'), 'welcome message names the leader');
      assert.ok(init.includes('local grant_audio = "1" == "1"'), 'default enables the grant');
      assert.ok(init.includes('strdl.grant_autoplay(function(audio_err)'), 'grant runs after start');
      assert.ok(init.includes('STRDL_VISUAL_AUDIO=0 opts out'), 'help documents the opt-out');
    },
  },
  {
    name: 'visual session STRDL_VISUAL_AUDIO=0 skips consent and offers the manual grant',
    fn() {
      const init = generated_init('0');
      assert.ok(init.includes('local grant_audio = "0" == "1"'), 'opt-out disables the grant');
      assert.ok(init.includes("audio not granted"), 'opt-out reports the state');
      assert.ok(init.includes(':StrdlEnableAudio'), 'opt-out keeps the manual grant hint');
    },
  },
  {
    name: 'baseline cases that require no playing set opt out of audio consent',
    fn() {
      /** @type {Array<[string, ReadonlyArray<{id: string, no_audio?: boolean, steps: string[]}>, string]>} */
      const baseline = [
        ['scope', scopeCases, 'S002-baseline'],
        ['spectrum', spectrumCases, 'X002-baseline'],
        ['spiral', spiralCases, 'S002-baseline'],
        ['animate', animateCases, 'A002-baseline'],
        ['pianoroll', pianorollCases, 'P002-baseline'],
        ['punchcard', punchcardCases, 'C002-baseline'],
        ['pitchwheel', pitchwheelCases, 'N002-baseline'],
      ];
      for (const [name, cases, id] of baseline) {
        const testCase = cases.find((item) => item.id === id);
        assert.ok(testCase, `${name} keeps its baseline case`);
        assert.equal(testCase.no_audio, true, `${name} baseline opts out of audio`);
      }
      for (const [name, cases] of baseline) {
        for (const testCase of cases) {
          if (testCase.no_audio) {
            assert.ok(testCase.steps.some((step) => /no audio|not granted|without audio/i.test(step)),
              `${name} ${testCase.id} only opts out when a step needs no audio`);
          }
        }
      }
    },
  },
  {
    name: 'wizard launchers forward the audio opt-out to the session',
    fn() {
      const scripts = [
        'scripts/scope-parity.mjs',
        'scripts/spectrum-parity.mjs',
        'scripts/spiral-parity.mjs',
        'scripts/animate-parity.mjs',
        'scripts/pianoroll-parity.mjs',
        'scripts/punchcard-parity.mjs',
        'scripts/pitchwheel-parity.mjs',
      ];
      for (const rel of scripts) {
        const source = readFileSync(join(ROOT, rel), 'utf8');
        assert.ok(source.includes("STRDL_VISUAL_AUDIO: testCase.no_audio ? '0' : '1'"),
          `${rel} forwards the audio policy`);
      }
    },
  },
];
