import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';

const DATA = fileURLToPath(new URL('../../lua/strdl/data/reference.json', import.meta.url));

export default [
  {
    name: 'generated reference data is bounded, attributed and filtered',
    async fn() {
      const data = JSON.parse(await readFile(DATA, 'utf8'));
      assert.equal(data.version, 1, 'versioned dataset');
      assert.equal(data.source, '@strudel/reference@1.2.2', 'source version is recorded');
      assert.equal(data.license, 'AGPL-3.0-or-later', 'license is recorded');
      assert.ok(typeof data.transformation === 'string' && data.transformation.length > 0,
        'transformation is documented');
      assert.ok(Array.isArray(data.entries) && data.entries.length > 100
        && data.entries.length < 1000, 'entry count is bounded');

      const excluded = ['codemirror', 'draw', 'midi', 'motion', 'osc', 'csound',
        'superdough', 'supradough'];
      for (const entry of data.entries) {
        assert.ok(typeof entry.name === 'string' && entry.name.length > 0
          && entry.name.length <= 64, 'entry has a bounded name');
        assert.ok(typeof entry.source === 'string' && entry.source.includes('/'),
          'entry records its source');
        assert.ok(['Controls', 'Pattern', 'Signal', 'Tonal', 'Web Audio'].includes(entry.category),
          'entry has a known category');
        const packageName = entry.source.split('/')[0];
        assert.ok(!excluded.includes(packageName), `excluded package ${packageName}`);
        assert.ok(!/superdirtonly/i.test(entry.description), 'superdirt-only entries removed');
        assert.ok(entry.params.length <= 8, 'params are bounded');
        assert.ok(entry.examples.length <= 1, 'examples are bounded');
        assert.ok(entry.description.length <= 600, 'description is bounded');
      }

      const note = data.entries.find((entry) => entry.name === 'note');
      assert.ok(note, 'core function note is present');
      assert.ok(note.examples.length === 1, 'note keeps one example');
    },
  },
];
