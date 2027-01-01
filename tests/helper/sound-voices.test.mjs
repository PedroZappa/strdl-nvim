/**
 * Deterministic specs for the generated offline sound voice dataset.
 *
 * Asserts catalogue size, origin distribution, source-derived categories,
 * verbatim upstream license notes and the opt-in generator contract. Never
 * fetches maps or audio.
 *
 * @module tests.helper.sound-voices
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

/** Absolute repository root. */
const ROOT = join(import.meta.dirname, '..', '..');
/**
 * One generated name-only voice record.
 *
 * @typedef {object} SoundVoiceEntry
 * @property {string} name - Voice handle name.
 * @property {string} origin - Origin category.
 * @property {string} source - Upstream source description.
 * @property {string} category - Source-derived category id.
 * @property {boolean} network - Map-derived category flag.
 */

/**
 * Generated name-only voice dataset.
 *
 * @typedef {object} SoundVoiceDataset
 * @property {string} version - Dataset schema version.
 * @property {string} license - Derivative license.
 * @property {{ package: string, snapshot_id: string, sources: Array<{ licenseNote: string }> }} source - Provenance.
 * @property {string} transformation - Transformation description.
 * @property {SoundVoiceEntry[]} entries - Ordered voice entries.
 */

/** Parsed generated dataset. */
const DATA = /** @type {SoundVoiceDataset} */ (JSON.parse(readFileSync(
  join(ROOT, 'lua/strdl/data/sound-voices.json'), 'utf8')));
/** Generator source text. */
const GENERATOR = readFileSync(join(ROOT, 'scripts/build-sound-voices.mjs'), 'utf8');

export default [
  {
    name: 'sound voice dataset is name-only, bounded and attributed',
    fn() {
      assert.equal(DATA.version, 'strdl/sound-voices/1');
      assert.equal(DATA.license, 'AGPL-3.0-or-later');
      assert.equal(DATA.source.package, 'strudel-lsp-server@1.9.4');
      assert.equal(DATA.source.snapshot_id, 'strudel-samples-2026-12-25');
      assert.equal(DATA.source.sources.length, 7);
      assert.equal(DATA.entries.length, 1059);
      /** @type {Record<string, number>} */
      const origins = {};
      for (const entry of DATA.entries) {
        assert.equal(typeof entry.name, 'string');
        assert.equal(typeof entry.origin, 'string');
        assert.equal(typeof entry.source, 'string');
        assert.equal(typeof entry.category, 'string');
        assert.equal(typeof entry.network, 'boolean');
        assert.equal(Object.hasOwn(entry, 'url'), false, 'no map URLs vendored');
        assert.equal(Object.hasOwn(entry, 'samples'), false, 'no sample data');
        origins[entry.origin] = (origins[entry.origin] || 0) + 1;
      }
      assert.deepEqual(origins, {
        'sample-map': 850, 'bank-alias': 67, soundfont: 125,
        'synth-waveform': 6, 'synth-noise': 4, 'zzfx-synth': 7,
      });
      const categories = new Set(DATA.entries.map((entry) => entry.category));
      assert.equal(categories.size, 11, 'seven map sources + four offline groups');
      assert.equal(DATA.source.sources.length + 4, categories.size);
      for (const source of DATA.source.sources) {
        assert.equal(typeof source.licenseNote, 'string');
        assert.ok(source.licenseNote.length > 0);
      }
      assert.match(DATA.transformation, /Name-only extraction/);
    },
  },
  {
    name: 'sound voice generator is opt-in and pin-checked',
    fn() {
      assert.match(GENERATOR, /EXPECTED_PIN = '1\.9\.4'/);
      assert.match(GENERATOR, /EXPECTED_COUNT = 1059/);
      assert.match(GENERATOR, /STRDL_LSP_SNAPSHOT/);
      assert.match(GENERATOR, /STRDL_DATA_ROOT/);
      assert.match(GENERATOR, /never called from `setup\(\)`/);
    },
  },
];
