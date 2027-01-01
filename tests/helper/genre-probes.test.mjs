/**
 * Deterministic specs for the opt-in genre preset probes and fixtures.
 *
 * Checks menu wiring, opt-in flags, generator single-source-of-truth and the
 * 23 generated fixture buffers without launching Chromium or audio.
 *
 * @module tests.helper.genre-probes
 */

import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

import { REAL_CHECKS, REPO_ROOT } from '../../scripts/menu.mjs';

/** Absolute fixture directory. */
const FIXTURE_DIR = join(REPO_ROOT, 'tests', 'fixtures', 'genre-presets');

export default [
  {
    name: 'genre probes are opt-in and wired through the menu',
    fn() {
      const expected = {
        'real-gm-fonts': ['tests/integration/real_gm_fonts.mjs', 'STRDL_REAL_GM_FONTS'],
        'real-genre-presets': ['tests/integration/real_genre_presets.mjs', 'STRDL_REAL_GENRE_PRESETS'],
        'real-genre-audio': ['tests/integration/real_genre_audio.mjs', 'STRDL_REAL_GENRE_AUDIO'],
      };
      for (const [id, [script, flag]] of Object.entries(expected)) {
        const entry = REAL_CHECKS.find((item) => item.id === id);
        assert.ok(entry, `${id} exists in REAL_CHECKS`);
        assert.deepEqual(entry.args, [script], `${id} script`);
        assert.equal(entry.env[flag], '1', `${id} opt-in flag`);
      }
      const generator = readFileSync(
        join(REPO_ROOT, 'scripts/build-genre-fixtures.mjs'), 'utf8');
      assert.match(generator, /strdl\.scaffold\.instrument_presets\(\)/);
    },
  },
  {
    name: 'generated preset fixtures are bounded and complete',
    fn() {
      const files = readdirSync(FIXTURE_DIR)
        .filter((name) => name.endsWith('.strudel')).sort();
      assert.equal(files.length, 23, 'five bundled anchors plus eighteen genre presets');
      for (const name of files) {
        const text = readFileSync(join(FIXTURE_DIR, name), 'utf8');
        assert.match(text, /const SCALE = /, `${name} defines SCALE`);
        assert.match(text, /setcpm\(BPM\/BEATS\)/, `${name} sets tempo`);
        assert.equal(text.includes('eval('), false, `${name} contains no eval call`);
      }
    },
  },
];
