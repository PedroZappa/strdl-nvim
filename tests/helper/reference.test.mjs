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


/**
 * One entry in the generated Strudel reference dataset.
 *
 * @typedef {object} ReferenceEntry
 * @property {string} name - Function or widget name.
 * @property {string} source - Upstream source path.
 * @property {string} category - Documented category.
 * @property {string} description - Prose description.
 * @property {Array<{type: string}>} params - Documented parameters.
 * @property {string[]} examples - Documented examples.
 * @property {string[]} synonyms - Alternative names or notation symbols.
 * @property {string[]} tags - Attribution tags.
 * @property {string[]} returns - Documented return types.
 */

/**
 * Generated Strudel reference dataset.
 *
 * @typedef {object} ReferenceData
 * @property {number} version - Dataset schema version.
 * @property {string} source - Dataset provenance.
 * @property {string} license - Dataset licence.
 * @property {string} transformation - Transformation provenance.
 * @property {Array<ReferenceEntry>} entries - Documented entries.
 */

const DATA = fileURLToPath(new URL('../../lua/strdl/data/reference.json', import.meta.url));
const WIDGET_OPTIONS = fileURLToPath(new URL('../../lua/strdl/data/widget-options.json', import.meta.url));

/** Generated reference dataset structure and prose-fidelity cases. */
export default [
  {
    name: 'generated reference data is bounded, attributed and filtered',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      assert.equal(data.version, 2, 'versioned dataset');
      assert.ok(data.source.includes('strudel-atlas'), 'Atlas provenance is recorded');
      assert.equal(data.license, 'AGPL-3.0-or-later', 'license is recorded');
      assert.ok(typeof data.transformation === 'string' && data.transformation.length > 0,
        'transformation is documented');
      assert.ok(Array.isArray(data.entries) && data.entries.length > 100
        && data.entries.length < 1000, 'entry count is bounded');
      const names = data.entries.map((entry) => entry.name);
      assert.equal(new Set(names).size, names.length, 'entry names are unique');

      const excluded = ['codemirror', 'midi', 'motion', 'osc', 'csound'];
      /** @type {string[]} */
      const excludedNames = [];
      const categories = ['Controls', 'Hydra', 'Pattern', 'Runtime', 'Signal', 'Tonal',
        'Visual', 'Web Audio', 'Samples'];
      for (const entry of data.entries) {
        assert.ok(typeof entry.name === 'string' && entry.name.length > 0
          && entry.name.length <= 64, 'entry has a bounded name');
        assert.ok(typeof entry.source === 'string' && entry.source.includes('/'),
          'entry records its source');
        assert.ok(categories.includes(entry.category), 'entry has a known category');
        const packageName = entry.source.split('/')[0];
        assert.ok(!excluded.includes(packageName), `excluded package ${packageName}`);
        assert.ok(!excludedNames.includes(entry.name), `excluded entry ${entry.name}`);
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

      const s = /** @type {ReferenceEntry} */ (data.entries.find((entry) => entry.name === 's'));
      assert.ok(s, 'core function s is present');
      assert.deepEqual(s.tags, ['superdough', 'samples', 'core'],
        'tags mirror the current web REPL');
      assert.deepEqual(s.returns, ['Pattern'], 'return type is recorded');
      assert.equal(s.params[0].type, 'string | Pattern', 'param type is recorded');
      assert.equal(s.examples.length, 2, 'both documented examples are kept');
      const soundAlias = data.entries.find((entry) => entry.name === 'soundAlias');
      assert.ok(soundAlias, 'related sound alias entry is present');
    },
  },
  {
    name: 'generated reference data documents the inline visual widget methods',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      const widgets = [
        '_pianoroll', '_punchcard', '_spiral', '_scope', '_spectrum', '_pitchwheel', '_animate',
      ];
      const visual = data.entries.filter((entry) => entry.category === 'Visual');
      assert.ok(visual.length >= widgets.length + 4,
        'Visual holds the inline widgets plus four upstream draw methods');
      for (const name of widgets) {
        const entry = visual.find((item) => item.name === name);
        assert.ok(entry, `${name} has a reference entry`);
        assert.equal(entry.source, 'strdl/visual.mjs', `${name} is marked plugin-curated`);
        assert.ok(entry.tags.includes('visualization'), `${name} is findable by its tag`);
        assert.ok(entry.description.length > 0 && entry.description.length <= 600,
          `${name} has bounded prose`);
        assert.ok(entry.examples.some((example) => example.includes(name)),
          `${name} example uses the method`);
        assert.deepEqual(entry.returns, ['Pattern'], `${name} returns a Pattern`);
      }
    },
  },
  {
    name: 'generated reference documents upstream draw visual methods',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      const names = ['pianoroll', 'pitchwheel', 'spiral', 'wordfall'];
      for (const name of names) {
        const entry = data.entries.find((item) => item.name === name);
        assert.ok(entry, `${name} has a reference entry`);
        assert.equal(entry.category, 'Visual', `${name} is in the Visual category`);
        assert.ok(entry.source.startsWith('draw/'), `${name} keeps draw provenance`);
        assert.ok(entry.tags.includes('visualization'), `${name} is findable by its tag`);
        assert.ok(entry.description.length > 0 && entry.description.length <= 600,
          `${name} has bounded prose`);
        assert.ok(entry.params.length <= 8 && entry.examples.length <= 4,
          `${name} keeps bounded params and examples`);
      }
      assert.ok(data.entries.some((entry) => entry.name === 'print'
        && entry.description.includes('strdl_print')),
        'print is documented as a bounded :StrdlLogs bridge (R-132)');
    },
  },
  {
    name: 'reference prose joins source soft wraps but keeps lists and paragraphs',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      const fm = data.entries.find((entry) => entry.name === 'fm');
      assert.ok(fm, 'fm entry is present');
      assert.deepEqual(fm.description.split('\n'), [
        'Sets the Frequency Modulation of the synth. Controls the modulation index, which defines the brightness of the sound.',
        '',
        'A number may be added afterwards to control the modulation index of any of the 8 individual FMs (e.g. fm3). Also, FMs may be routed into each other with matrix commands like fm13, which would send fm1 back into fm3',
      ], 'JSDoc soft wraps join into sentences while the paragraph break stays');

      const s = /** @type {ReferenceEntry} */ (data.entries.find((entry) => entry.name === 's'));
      assert.ok(s.description.includes('parameters separated by \':\'.'),
        'a wrapped sentence stays on one line');

      const transpose = /** @type {ReferenceEntry} */ (data.entries.find((entry) => entry.name === 'transpose'));
      const lines = transpose.description.split('\n');
      assert.ok(lines[0].startsWith('Change the pitch of each value by the given amount.'),
        'soft-wrapped prose is joined');
      assert.deepEqual(lines.slice(lines.indexOf('M = major'), lines.indexOf('d = diminished') + 1), [
        'M = major', 'm = minor', 'P = perfect', 'A = augmented', 'd = diminished',
      ], 'list items stay on their own lines');
    },
  },
  {
    name: 'reference prose keeps its structure and code examples keep Strudel syntax',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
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
  {
    name: 'generated reference documents mini-notation operators',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      const mini = data.entries.filter((entry) => entry.tags.includes('mini-notation'));
      assert.ok(mini.length >= 16, 'mini-notation operator entries are curated');
      const rest = mini.find((entry) => entry.name === 'mini_rest');
      assert.ok(rest && rest.synonyms.includes('~') && rest.synonyms.includes('-'),
        'rest operators ~ and - are documented');
      const replicate = mini.find((entry) => entry.name === 'mini_replicate');
      assert.ok(replicate && replicate.synonyms.includes('!'),
        'replicate shorthand ! is documented');
      const euclid = mini.find((entry) => entry.name === 'mini_euclid');
      assert.ok(euclid && euclid.examples.some((example) => example.includes('(3,8,1)')),
        'euclidean rhythm with rotation is documented');
    },
  },
  {
    name: 'generated reference includes Atlas prose and editor-owned runtime facts',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      assert.ok(data.transformation.includes('generated/live-docs-normalized.json'),
        'Atlas normalized prose provenance is recorded');
      assert.ok(data.transformation.includes('ADR-0086'), 'ADR-0086 is referenced');
      for (const name of ['amp', 'squiz', 'unit', 'cpm', 'crossfade']) {
        const entry = data.entries.find((item) => item.name === name);
        assert.ok(entry, `${name} 1.3/1.4 API fact is present`);
        assert.ok(entry.source.startsWith('strdl/editor-runtime-fact'),
          `${name} records editor-owned runtime provenance`);
        assert.ok(entry.tags.includes('editor-runtime-fact'),
          `${name} is tagged as an editor runtime fact`);
      }
      const ftranspose = data.entries.find((entry) => entry.name === 'ftranspose');
      assert.ok(ftranspose && ftranspose.source.includes('xen/'),
        'current xen.mjs prose is included');
      const mini = data.entries.find((entry) => entry.name === 'mini_euclid');
      assert.ok(mini && mini.source.startsWith('strudel-atlas/operator.mini.'),
        'mini-notation operator prose comes from Atlas');
    },
  },
  {
    name: 'reference documents slider and cat user-facing methods',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      const slider = data.entries.find((entry) => entry.name === 'slider');
      assert.ok(slider, 'slider has a reference entry');
      const sliderParams = /** @type {Array<{name: string}>} */ (
        /** @type {unknown} */ (slider.params));
      assert.deepEqual(sliderParams.map((param) => param.name),
        ['value', 'min', 'max', 'step'], 'slider parameters are documented');
      assert.ok(slider.description.includes('extmark'),
        'slider describes the strdl.nvim live control contract');
      assert.ok(slider.source.startsWith('strdl/editor-runtime-fact'),
        'slider records editor-owned runtime provenance');
      const cat = data.entries.find((entry) => entry.name === 'cat');
      assert.ok(cat, 'cat has a reference entry');
      assert.ok(cat.examples.some((example) => example.includes('cat("e5"')),
        'cat keeps the documented example');
      assert.ok(cat.source.startsWith('strdl/editor-runtime-fact'),
        'cat records editor-owned runtime provenance');
    },
  },
  {
    name: 'send-surface entries reflect the pinned 1.4.0 unavailable methods',
    async fn() {
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      for (const name of ['midi', 'osc']) {
        const entry = data.entries.find((item) => item.name === name);
        assert.ok(entry, `${name} has a reference entry`);
        assert.ok(entry.tags.includes('unavailable'), `${name} is marked unavailable`);
        assert.deepEqual(entry.examples, [], `${name} carries no failing example`);
        assert.deepEqual(entry.returns, [], `${name} records no Pattern return`);
        assert.ok(entry.description.includes('@strudel/web@1.4.0'),
          `${name} names the pinned version`);
      }
      const midi = data.entries.find((item) => item.name === 'midi');
      assert.ok(midi, 'midi entry exists');
      assert.ok(midi.description.includes('midiport')
        && midi.description.includes(':StrdlConfigureMidi'),
      'midi points to the reachable MIDI controls and opt-in enable command');
      const osc = data.entries.find((item) => item.name === 'osc');
      assert.ok(osc, 'osc entry exists');
      assert.ok(osc.description.includes(':StrdlConfigureOsc'),
        'osc points to the helper WebSocket transport');
    },
  },
  {
    name: 'option-key schema covers curated widgets and documented option params',
    async fn() {
      /** @type {{version: number, source: string, entries: Record<string, {label: string}[]>}} */
      const schema = JSON.parse(await readFile(WIDGET_OPTIONS, 'utf8'));
      const data = /** @type {ReferenceData} */ (JSON.parse(await readFile(DATA, 'utf8')));
      assert.equal(schema.version, 1, 'widget option schema version');
      for (const name of ['_pianoroll', '_punchcard', '_spiral', '_scope',
        '_spectrum', '_pitchwheel', '_animate']) {
        const entry = data.entries.find((item) => item.name === name);
        assert.ok(entry, `${name} has a reference entry`);
        const expected = entry.params.map((param) => /** @type {{name: string}} */ (
          /** @type {unknown} */ (param)).name);
        assert.deepEqual(schema.entries[name].map((item) => item.label), expected,
          `${name} option keys match its reference params`);
        const bare = name.startsWith('_') ? name.slice(1) : `_${name}`;
        assert.deepEqual(schema.entries[bare], schema.entries[name],
          `${name} and ${bare} share one option schema`);
      }
      for (const [name, expected] of Object.entries({
        initHydra: ['detectAudio', 'feedStrudel', 'src', 'contextType',
          'pixelRatio', 'pixelated'],
        lfo: ['control', 'subControl', 'rate', 'sync', 'depth', 'depthabs',
          'dcoffset'],
        print: ['width', 'height', 'maxLines', 'round', 'padding'],
      })) {
        assert.deepEqual((schema.entries[name] || []).map((item) => item.label),
          expected, `${name} option keys come from its documented params`);
      }
      assert.ok(schema.source.includes('reference.json'),
        'schema records both curated widget and reference provenance');
    },
  },
];
