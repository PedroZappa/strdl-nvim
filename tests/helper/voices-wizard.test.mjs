/**
 * Deterministic specs for the opt-in voices wizard catalog and CLI.
 *
 * Verifies unique escalating cases, tier membership, self-contained buffers
 * and non-launching CLI paths. Never launches Neovim or a network request.
 *
 * @module tests.helper.voices-wizard
 */

import assert from 'node:assert/strict';

import {
  CASES, CHECKLIST_VERSION, RESULTS_DIR, TIERS, main,
} from '../../scripts/voices-wizard.mjs';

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
    name: 'voices wizard catalog escalates monotonically',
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
        assert.ok(testCase.steps.length >= 3, `${testCase.id} steps`);
        assert.ok(testCase.check.length > 10, `${testCase.id} check`);
      }
      assert.equal(CASES.length, 6);
      assert.equal(CHECKLIST_VERSION, 'strdl/voices-wizard/1');
      assert.ok(RESULTS_DIR.endsWith('tests/fixtures/voices-wizard/results'));
    },
  },
  {
    name: 'voices wizard list and help are deterministic without a TTY',
    fn() {
      assert.equal(process.stdin.isTTY, undefined);
      return capture(() => main(['--list'])).then((listed) => {
        assert.match(listed, /T1 — browse and insert/);
        assert.match(listed, /STRESS — sidebar and audio/);
        assert.match(listed, /SV001-category-fuzzy-query/);
        assert.match(listed, /SV006-audible-handles-consent/);
        return capture(() => main(['--help']));
      }).then((help) => {
        assert.match(help, /--resume/);
        assert.match(help, /docs\/VOICES_MANUAL.md/);
        return assert.rejects(() => main(['--run']), /needs an interactive terminal/);
      });
    },
  },
];
