/**
 * Deterministic specs for the opt-in genre preset wizard catalog and CLI.
 *
 * Verifies unique escalating cases, monotonic complexity, tier membership,
 * self-contained case buffers, result contract and non-launching CLI paths.
 * Never launches Neovim, a browser or a network request.
 *
 * @module tests.helper.genre-presets-wizard
 */

import assert from 'node:assert/strict';

import {
  CASES, CHECKLIST_VERSION, RESULTS_DIR, TIERS, main,
} from '../../scripts/genre-presets-wizard.mjs';

/**
 * Capture stdout produced by one wizard action.
 *
 * @param {function(): Promise<void>} action - Action whose output is captured.
 * @returns {Promise<string>} Captured stdout text.
 */
async function capture(action) {
  const original = process.stdout.write;
  let output = '';
  process.stdout.write = (chunk) => {
    output += String(chunk);
    return true;
  };
  try {
    await action();
  } finally {
    process.stdout.write = original;
  }
  return output;
}

export default [
  {
    name: 'genre presets wizard catalog escalates monotonically',
    fn() {
      const ids = new Set();
      const tiers = TIERS.map((tier) => tier.id);
      let previous = 0;
      for (const testCase of CASES) {
        assert.equal(ids.has(testCase.id), false, `duplicate id ${testCase.id}`);
        ids.add(testCase.id);
        assert.ok(tiers.includes(testCase.tier), `unknown tier ${testCase.tier}`);
        assert.ok(testCase.complexity > previous, `${testCase.id} complexity`);
        previous = testCase.complexity;
        assert.ok(testCase.steps.length >= 2, `${testCase.id} steps`);
        assert.ok(testCase.check.length > 10, `${testCase.id} check`);
      }
      assert.equal(CASES.length, 24);
      assert.equal(CHECKLIST_VERSION, 'strdl/genre-presets-wizard/1');
      assert.ok(RESULTS_DIR.endsWith('tests/fixtures/genre-presets-wizard/results'));
    },
  },
  {
    name: 'genre presets wizard list and help are deterministic without a TTY',
    fn() {
      assert.equal(process.stdin.isTTY, undefined);
      return capture(() => main(['--list'])).then((listed) => {
        assert.match(listed, /T1 — offline baselines/);
        assert.match(listed, /STRESS — masking and hazards/);
        assert.match(listed, /GP001-warm-offline-baseline/);
        assert.match(listed, /GP013-wave2-candidate-probe/);
        assert.match(listed, /GP014-wave2-audition-gate/);
        assert.match(listed, /WAVE2 — Wave 2 audition/);
        assert.match(listed, /GP024-wave2-tuba/);
        return capture(() => main(['--help']));
      }).then((help) => {
        assert.match(help, /--resume/);
        assert.match(help, /docs\/GENRE_PRESETS_MANUAL.md/);
        return assert.rejects(() => main(['--run']), /needs an interactive terminal/);
      });
    },
  },
];
