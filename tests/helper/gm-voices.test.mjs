/**
 * Deterministic specs for the generated GM voice dataset and its generator.
 *
 * Asserts exact agreement with the helper's `GM_FONTS` export, provenance
 * metadata and `network_required` derivation without opening a network
 * connection or running the generator during the gate.
 *
 * @module tests.helper.gm-voices
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { GM_FONTS } from '../../runtime-helper/public/soundfonts.mjs';

/** Absolute repository root. */
const ROOT = join(import.meta.dirname, '..', '..');
/** Generated dataset text. */
const DATA_TEXT = readFileSync(join(ROOT, 'lua/strdl/data/gm-voices.json'), 'utf8');
/** Generator source text. */
const GENERATOR = readFileSync(join(ROOT, 'scripts/build-gm-voices.mjs'), 'utf8');
/**
 * One generated GM voice record.
 *
 * @typedef {object} GmVoiceRecord
 * @property {string} name - Registered GM voice name.
 * @property {string[]} presets - Candidate WebAudioFont bank basenames.
 * @property {boolean} network_required - On-demand fetch requirement.
 */

/**
 * Generated GM voice catalogue.
 *
 * @typedef {object} GmVoiceDataset
 * @property {string} version - Dataset schema version.
 * @property {Record<string,string>} source - Provenance metadata.
 * @property {boolean} network_required - Dataset-wide fetch requirement.
 * @property {GmVoiceRecord[]} voices - Ordered voice records.
 */

/** Parsed dataset. */
const DATA = /** @type {GmVoiceDataset} */ (JSON.parse(DATA_TEXT));

export default [
  {
    name: 'GM voice dataset matches helper GM_FONTS exactly',
    fn() {
      assert.equal(DATA.version, 'strdl/gm-voices/1');
      assert.equal(DATA.network_required, true);
      const expected = Object.keys(GM_FONTS).sort();
      const actual = DATA.voices.map((voice) => voice.name);
      assert.deepEqual(actual, expected);
      for (const voice of DATA.voices) {
        assert.deepEqual(voice.presets, GM_FONTS[voice.name]);
        assert.equal(voice.network_required, true);
      }
    },
  },
  {
    name: 'GM voice dataset records upstream provenance and license note',
    fn() {
      assert.equal(DATA.source.module, 'runtime-helper/public/soundfonts.mjs');
      assert.equal(DATA.source.export, 'GM_FONTS');
      assert.equal(DATA.source.upstream, '@strudel/soundfonts/gm.mjs');
      assert.match(DATA.source.font_base, /^https:\/\//);
      assert.match(DATA.source.license_note, /MIT/);
      assert.match(GENERATOR, /build-gm-voices/);
      assert.match(GENERATOR, /GM_FONTS/);
      assert.equal(DATA_TEXT.endsWith('\n'), true);
    },
  },
];
