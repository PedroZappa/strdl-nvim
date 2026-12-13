/**
 * Deterministic gate for the generated Strudel reference dataset.
 *
 * Reads `lua/strdl/data/reference.json` from disk and verifies version,
 * attribution/licence metadata, bounded entry shape, excluded packages,
 * filtered entries and preservation of prose structure and Strudel syntax in
 * examples. The dataset is a local build artifact; no real browser, LSP server,
 * Telescope picker, network access or telemetry is involved in this gate.
 *
 * @module tests.helper.reference
 */
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

const DATA = fileURLToPath(new URL('../../lua/strdl/data/reference.json', import.meta.url));

/** Generated reference dataset structure and prose-fidelity cases. */
export default [
  {
    name: 'generated reference data is bounded, attributed and filtered',
    async fn() {
      const data = JSON.parse(await readFile(DATA, 'utf8'));
      assert.equal(data.version, 2, 'versioned dataset');
      assert.ok(data.source.includes('strudel.cc live REPL docs'), 'source is recorded');
      assert.equal(data.license, 'AGPL-3.0-or-later', 'license is recorded');
      assert.ok(typeof data.transformation === 'string' && data.transformation.length > 0,
        'transformation is documented');
      assert.ok(Array.isArray(data.entries) && data.entries.length > 100
        && data.entries.length < 1000, 'entry count is bounded');

      const excluded = ['codemirror', 'draw', 'midi', 'motion', 'osc', 'csound'];
      const categories = ['Controls', 'Pattern', 'Signal', 'Tonal', 'Web Audio', 'Samples'];
      for (const entry of data.entries) {
        assert.ok(typeof entry.name === 'string' && entry.name.length > 0
          && entry.name.length <= 64, 'entry has a bounded name');
        assert.ok(typeof entry.source === 'string' && entry.source.includes('/'),
          'entry records its source');
        assert.ok(categories.includes(entry.category), 'entry has a known category');
        const packageName = entry.source.split('/')[0];
        assert.ok(!excluded.includes(packageName), `excluded package ${packageName}`);
        assert.ok(!/superdirtonly/i.test(entry.description), 'superdirt-only entries removed');
        assert.ok(entry.params.length <= 8, 'params are bounded');
        assert.ok(entry.examples.length <= 4, 'examples are bounded');
        assert.ok(entry.tags.length <= 6, 'tags are bounded');
        assert.ok(entry.returns.length <= 2, 'returns are bounded');
        assert.ok(entry.description.length <= 600, 'description is bounded');
        for (const param of entry.params) {
          assert.ok(typeof param.type === 'string', 'param type is recorded');
        }
      }

      const s = data.entries.find((entry) => entry.name === 's');
      assert.ok(s, 'core function s is present');
      assert.deepEqual(s.tags, ['superdough', 'samples'], 'tags mirror the web REPL');
      assert.deepEqual(s.returns, ['Pattern'], 'return type is recorded');
      assert.equal(s.params[0].type, 'string | Pattern', 'param type is recorded');
      assert.equal(s.examples.length, 2, 'both documented examples are kept');
      const soundAlias = data.entries.find((entry) => entry.name === 'soundAlias');
      assert.ok(soundAlias, 'related sound alias entry is present');
    },
  },
  {
    name: 'reference prose keeps its structure and code examples keep Strudel syntax',
    async fn() {
      const data = JSON.parse(await readFile(DATA, 'utf8'));
      const note = data.entries.find((entry) => entry.name === 'note');
      assert.ok(note, 'note entry is present');
      assert.deepEqual(note.description.split('\n'), [
        'Plays the given note name or midi number. A note name consists of',
        '',
        'a letter (a-g or A-G)',
        'optional accidentals (b or #)',
        'optional (possibly negative) octave number (0-9). Defaults to 3',
        'Examples of valid note names: c, bb, Bb, f#, c3, A4, Eb2, c#5',
        '',
        'You can also use midi numbers instead of note names, where 69 is mapped to A4 440Hz in 12EDO.',
      ], 'paragraphs, list lines and inline code survive conversion');

      for (const entry of data.entries) {
        assert.ok(!/ ,/.test(entry.description), `no stray space before a comma: ${entry.name}`);
        assert.ok(!/&(?:lt|gt|amp|quot|apos|nbsp|#39);/i.test(entry.description),
          `HTML entities are decoded: ${entry.name}`);
      }

      const n = data.entries.find((entry) => entry.name === 'n');
      assert.ok(n && n.examples.some((example) => example.includes('.n("<0 1>")')),
        'Strudel alternation syntax is not stripped from code examples');
    },
  },
];
