#!/usr/bin/env node
/**
 * Build the offline GM voice catalogue from the helper's registered `GM_FONTS`.
 *
 * The helper module owns the authoritative, bounded set of GM soundfont names
 * and candidate WebAudioFont banks. This opt-in developer generator copies the
 * name list and provenance metadata into `lua/strdl/data/gm-voices.json` so
 * the editor can validate preset voices and derive `network_required` tags
 * without importing or executing browser-side code. Never called from
 * `setup()`, the test gate, the sidebar or any picker. See R-154.
 *
 * @module scripts.build-gm-voices
 */

import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { GM_FONTS } from '../runtime-helper/public/soundfonts.mjs';

/** Absolute repository root. */
const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
/** Generated editor-side voice dataset. */
const TARGET = join(ROOT, 'lua', 'strdl', 'data', 'gm-voices.json');

/**
 * One generated GM voice record.
 *
 * @typedef {object} GmVoiceRecord
 * @property {string} name - Registered GM voice name.
 * @property {string[]} presets - Candidate WebAudioFont bank basenames.
 * @property {true} network_required - Always true for GM soundfonts.
 */

/**
 * Generated GM voice catalogue.
 *
 * @typedef {object} GmVoiceDataset
 * @property {string} version - Dataset schema version.
 * @property {Record<string,string>} source - Provenance and license metadata.
 * @property {true} network_required - All catalogue voices need network fetch.
 * @property {GmVoiceRecord[]} voices - Ordered voice records.
 */

/**
 * Compose the deterministic dataset from the helper's GM_FONTS export.
 *
 * @returns {GmVoiceDataset} Serializable catalogue with provenance and voices.
 * @throws {Error} When `GM_FONTS` is empty or malformed.
 */
function build_dataset() {
  const entries = Object.entries(GM_FONTS);
  if (entries.length === 0) {
    throw new Error('GM_FONTS is empty');
  }
  const voices = entries
    .sort(([left], [right]) => left.localeCompare(right))
    .map(([name, presets]) => {
      if (!Array.isArray(presets) || presets.length === 0) {
        throw new Error(`GM_FONTS entry has no preset banks: ${name}`);
      }
      return {
        name, presets: [...presets],
        network_required: /** @type {true} */ (true),
      };
    });
  return {
    version: 'strdl/gm-voices/1',
    source: {
      module: 'runtime-helper/public/soundfonts.mjs',
      export: 'GM_FONTS',
      font_base: 'https://felixroos.github.io/webaudiofontdata/sound',
      upstream: '@strudel/soundfonts/gm.mjs',
      license_note: 'WebAudioFont data (MIT) hosted upstream; bundled SF2 '
        + 'sources (FluidR3, GeneralUserGS, JCLive, Aspirin, Chaos) carry '
        + 'their own upstream licenses; see '
        + 'docs/adr/0072-upstream-init-hooks-parity.md.',
    },
    network_required: true,
    voices,
  };
}

/**
 * Generate the catalogue file and print a short confirmation.
 *
 * @returns {void} Nothing; writes the dataset to disk.
 */
function main() {
  const dataset = build_dataset();
  writeFileSync(TARGET, `${JSON.stringify(dataset, null, 2)}\n`, 'utf8');
  process.stdout.write(`[gm-voices] wrote ${dataset.voices.length} voices to ${TARGET}\n`);
}

main();
