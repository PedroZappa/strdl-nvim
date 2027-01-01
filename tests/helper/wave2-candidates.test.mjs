/**
 * Deterministic specs for the Wave 2 audition-only candidate gate.
 *
 * Verifies that the ten ranked candidates are verbatim upstream GM names,
 * absent from the shipped `GM_FONTS` catalogue, mapped to the banks verified
 * by the opt-in `make real-gm-fonts` probe, and gated behind an explicit
 * audition environment variable. No network or audio is used here.
 *
 * @module tests.helper.wave2-candidates
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { GM_FONTS, WAVE2_CANDIDATES } from '../../runtime-helper/public/soundfonts.mjs';

/** Absolute repository root. */
const ROOT = join(import.meta.dirname, '..', '..');

/**
 * Read one repository file as UTF-8 text.
 *
 * @param {string} relative - Path relative to the repository root.
 * @returns {string} File contents.
 */
function read(relative) {
  return readFileSync(join(ROOT, relative), 'utf8');
}

/** Verified bank basenames from the opt-in `make real-gm-fonts` probe. */
const VERIFIED_BANKS = /** @type {Readonly<Record<string, string>>} */ (Object.freeze({
  gm_electric_bass_finger: '0330_JCLive_sf2_file',
  gm_drawbar_organ: '0160_JCLive_sf2_file',
  gm_overdriven_guitar: '0290_JCLive_sf2_file',
  gm_alto_sax: '0650_JCLive_sf2_file',
  gm_vibraphone: '0110_JCLive_sf2_file',
  gm_clavinet: '0070_JCLive_sf2_file',
  gm_pad_warm: '0890_JCLive_sf2_file',
  gm_choir_aahs: '0520_JCLive_sf2_file',
  gm_acoustic_guitar_steel: '0250_JCLive_sf2_file',
  gm_tuba: '0580_JCLive_sf2_file',
}));

export default [
  {
    name: 'Wave 2 candidates are unregistered upstream names with probed banks',
    fn() {
      assert.equal(Object.isFrozen(WAVE2_CANDIDATES), true);
      assert.deepEqual(Object.keys(WAVE2_CANDIDATES).sort(),
        Object.keys(VERIFIED_BANKS).sort());
      const upstream = read(
        'runtime-helper/public/vendor/@strudel/repl/dist/index.js');
      for (const [name, banks] of Object.entries(WAVE2_CANDIDATES)) {
        assert.equal(Object.hasOwn(GM_FONTS, name), false,
          `${name} must not be in the shipped GM_FONTS catalogue`);
        assert.deepEqual(banks, [VERIFIED_BANKS[name]], `${name} bank`);
        assert.ok(upstream.includes(`'${name}'`) || upstream.includes(`"${name}"`),
          `${name} must be an upstream gm.mjs key`);
      }
      const dataset = JSON.parse(read('lua/strdl/data/gm-voices.json'));
      assert.equal(dataset.voices.length, 21,
        'generated editor catalogue still has only the 21 audited voices');
    },
  },
  {
    name: 'Wave 2 registration is gated behind an explicit opt-in env',
    fn() {
      const browser = read('runtime-helper/browser.mjs');
      const page = read('runtime-helper/public/index.html');
      const fonts = read('runtime-helper/public/soundfonts.mjs');
      assert.match(browser, /STRDL_WAVE2_AUDITION === '1'/);
      assert.match(browser, /query\.set\('wave2', '1'\)/);
      assert.match(page, /wave2Audition \? WAVE2_CANDIDATES : undefined/);
      assert.match(fonts, /\{\s*\.\.\.GM_FONTS,\s*\.\.\.extraFonts\s*\}/);
    },
  },
];
