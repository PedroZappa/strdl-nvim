#!/usr/bin/env node
// Build the offline editor reference dataset from the vendored
// @strudel/reference bundle. Opt-in only: never called from setup() or gates.

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = path.join(ROOT, 'runtime-helper', 'public', 'vendor', '@strudel',
  'reference', 'dist', 'index.mjs');
const TARGET = path.join(ROOT, 'lua', 'strdl', 'data', 'reference.json');

// The bundle embeds a JSON array in a template literal. Evaluate only that
// expression in an isolated context; no other source from the bundle is run.
const source = fs.readFileSync(SOURCE, 'utf8');
const marker = 'JSON.parse(`';
const start = source.indexOf(marker);
const end = source.indexOf('`), n = {', start);
if (start < 0 || end < 0) {
  throw new Error('vendored @strudel/reference layout is not recognised');
}
const entries = vm.runInNewContext(
  'JSON.parse(`' + source.slice(start + marker.length, end) + '`)',
);
if (!Array.isArray(entries)) {
  throw new Error('vendored @strudel/reference data is not an array');
}

// Evidence from the vendored bundle: entries carry meta.path values such as
// /packages/core/... . Only editor-relevant packages are kept. CodeMirror
// widgets and superdirt-only controls are excluded.
const ALLOWED_PACKAGES = new Set(['core', 'tonal', 'webaudio']);
const MAX_EXAMPLES = 1;
const MAX_PARAMS = 8;
const MAX_TEXT = 600;
const CATEGORIES = {
  'controls.mjs': 'Controls',
  'pattern.mjs': 'Pattern',
  'signal.mjs': 'Signal',
  'tonal.mjs': 'Tonal',
  'webaudio.mjs': 'Web Audio',
};

function package_of(entry) {
  const parts = String(entry?.meta?.path ?? '').split('/');
  const index = parts.indexOf('packages');
  return index >= 0 ? parts[index + 1] : '';
}

function text(value) {
  return typeof value === 'string' ? value.slice(0, MAX_TEXT) : '';
}

function plain(value) {
  return text(value)
    .replace(/<[^>]*>/g, ' ')
    .replace(/\\n/g, '\n')
    .replace(/\s+/g, ' ')
    .trim();
}

function is_superdirt_only(entry) {
  return (Array.isArray(entry.tags) ? entry.tags : []).some(
    (tag) => String(tag?.title ?? '').toLowerCase() === 'superdirtonly',
  );
}

const filtered = [];
for (const entry of entries) {
  if (!ALLOWED_PACKAGES.has(package_of(entry)) || is_superdirt_only(entry)) {
    continue;
  }
  const name = typeof entry.name === 'string' ? entry.name : '';
  if (name === '' || name.length > 64) {
    continue;
  }
  const item = {
    name,
    longname: typeof entry.longname === 'string' ? entry.longname.slice(0, 64) : name,
    description: plain(entry.description),
    params: (Array.isArray(entry.params) ? entry.params : []).slice(0, MAX_PARAMS).map((param) => ({
      name: typeof param.name === 'string' ? param.name.slice(0, 32) : '',
      description: plain(param.description),
    })).filter((param) => param.name !== ''),
    examples: (Array.isArray(entry.examples) ? entry.examples : [])
      .slice(0, MAX_EXAMPLES)
      .map(plain)
      .filter((example) => example !== ''),
    synonyms: (Array.isArray(entry.synonyms) ? entry.synonyms : [])
      .filter((value) => typeof value === 'string' && value !== '')
      .slice(0, 8)
      .map((value) => value.slice(0, 32)),
    source: `${package_of(entry)}/${String(entry.meta?.filename ?? '').slice(0, 64)}`,
    category: CATEGORIES[String(entry.meta?.filename ?? '')]
      || (package_of(entry) === 'tonal' ? 'Tonal'
        : package_of(entry) === 'webaudio' ? 'Web Audio' : 'Pattern'),
  };
  filtered.push(item);
}

const result = {
  version: 1,
  source: '@strudel/reference@1.2.2',
  license: 'AGPL-3.0-or-later',
  transformation: 'filtered to core/tonal/webaudio; superdirtOnly and CodeMirror entries removed; HTML stripped; examples and params bounded',
  entries: filtered,
};

fs.mkdirSync(path.dirname(TARGET), { recursive: true });
fs.writeFileSync(TARGET, JSON.stringify(result) + '\n', 'utf8');
console.log(`Wrote ${filtered.length} reference entries to ${path.relative(ROOT, TARGET)}`);
