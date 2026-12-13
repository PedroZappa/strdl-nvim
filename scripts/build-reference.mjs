#!/usr/bin/env node
// Build the offline editor reference dataset from the vendored Strudel docs
// dataset. Opt-in only: never called from setup() or gates.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = path.join(ROOT, 'runtime-helper', 'public', 'vendor', '@strudel',
  'reference', 'dist', 'live-docs.json');
const TARGET = path.join(ROOT, 'lua', 'strdl', 'data', 'reference.json');

const entries = JSON.parse(fs.readFileSync(SOURCE, 'utf8'));
if (!Array.isArray(entries)) {
  throw new Error('vendored Strudel docs data is not an array');
}

// The docs mix editor-only widgets, superdirt-only controls and internal
// helpers. Only editor-relevant packages are kept; see ADR-0039 and
// vendor/@strudel/reference/PROVENANCE.md.
const ALLOWED_PACKAGES = new Set([
  'core', 'pattern', 'tonal', 'webaudio', 'superdough',
]);
const MAX_EXAMPLES = 4;
const MAX_PARAMS = 8;
const MAX_SYNONYMS = 8;
const MAX_TAGS = 6;
const MAX_RETURNS = 2;
const MAX_TEXT = 600;
const CATEGORIES = {
  'controls.mjs': 'Controls',
  'pattern.mjs': 'Pattern',
  'signal.mjs': 'Signal',
  'tonal.mjs': 'Tonal',
  'webaudio.mjs': 'Web Audio',
  'superdough.mjs': 'Samples',
  'sampler.mjs': 'Samples',
};

function package_of(entry) {
  const parts = String(entry?.meta?.path ?? '').split('/');
  const index = parts.indexOf('packages');
  return index >= 0 ? parts[index + 1] : '';
}

// Sentinel for a paragraph boundary. It cannot occur in the source text.
const PARAGRAPH = '\u0001';

// Prose from the REPL docs is rendered HTML. Convert it to plain text while
// keeping its shape: closing block tags end a paragraph, list items and <br>
// get their own lines, inline tags vanish without adding spaces (so
// `<code>c</code>, <code>bb</code>` becomes `c, bb`), and entities are decoded.
// Bound after conversion so tag-heavy text is not cut off in mid-tag.
function plain(value) {
  if (typeof value !== 'string') {
    return '';
  }
  const normalized = value
    .replace(/\\n/g, '\n')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(p|div|h[1-6]|blockquote|pre)\s*>/gi, PARAGRAPH)
    .replace(/<\/?(ul|ol)\b[^>]*>/gi, '')
    .replace(/<li\b[^>]*>/gi, '\n')
    .replace(/<\/li\b[^>]*>/gi, '')
    .replace(/<[^>]*>/g, '')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#(?:39|x27);|&apos;/gi, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&');

  const lines = [];
  for (const block of normalized.split(PARAGRAPH)) {
    const blockLines = block
      .split('\n')
      .map((line) => line.replace(/[ \t]+/g, ' ').trim())
      .filter((line) => line !== '');
    for (const line of blockLines) {
      lines.push(line);
    }
    if (blockLines.length > 0) {
      lines.push('');
    }
  }
  while (lines.length > 0 && lines[lines.length - 1] === '') {
    lines.pop();
  }
  return lines.join('\n').slice(0, MAX_TEXT);
}

// Examples are Strudel code, not HTML. In particular `<0 1>` is pattern
// alternation syntax and must survive verbatim, so only escaped newlines are
// normalized here; running examples through the prose converter would erase
// those tokens.
function code(value) {
  if (typeof value !== 'string') {
    return '';
  }
  return value.replace(/\\n/g, '\n').trim().slice(0, MAX_TEXT);
}

function tag_names(entry) {
  return (Array.isArray(entry.tags) ? entry.tags : [])
    .map((tag) => String(typeof tag === 'string' ? tag : (tag?.title ?? '')).toLowerCase());
}

function is_excluded(entry) {
  const names = tag_names(entry);
  return names.includes('noautocomplete') || names.includes('superdirtonly');
}

function type_names(type) {
  return (Array.isArray(type?.names) ? type.names : [])
    .filter((name) => typeof name === 'string' && name !== '')
    .slice(0, 4)
    .join(' | ');
}

const filtered = [];
for (const entry of entries) {
  if (!ALLOWED_PACKAGES.has(package_of(entry)) || is_excluded(entry)) {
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
      type: type_names(param.type).slice(0, 80),
      description: plain(param.description),
    })).filter((param) => param.name !== ''),
    examples: (Array.isArray(entry.examples) ? entry.examples : [])
      .slice(0, MAX_EXAMPLES)
      .map(code)
      .filter((example) => example !== ''),
    synonyms: (Array.isArray(entry.synonyms) ? entry.synonyms : [])
      .filter((value) => typeof value === 'string' && value !== '')
      .slice(0, MAX_SYNONYMS)
      .map((value) => value.slice(0, 32)),
    tags: tag_names(entry)
      .filter((tag) => tag !== '' && tag !== 'noautocomplete' && tag !== 'superdirtonly')
      .slice(0, MAX_TAGS)
      .map((tag) => tag.slice(0, 32)),
    returns: (Array.isArray(entry.returns) ? entry.returns : [])
      .slice(0, MAX_RETURNS)
      .map((value) => type_names(value.type).slice(0, 80))
      .filter((value) => value !== ''),
    source: `${package_of(entry)}/${String(entry.meta?.filename ?? '').slice(0, 64)}`,
    category: CATEGORIES[String(entry.meta?.filename ?? '')]
      || (package_of(entry) === 'tonal' ? 'Tonal'
        : package_of(entry) === 'webaudio' ? 'Web Audio'
          : package_of(entry) === 'superdough' ? 'Samples' : 'Pattern'),
  };
  filtered.push(item);
}

const result = {
  version: 2,
  source: 'strudel.cc live REPL docs (Strudel 1.2.5), fetched 2026-12-13',
  license: 'AGPL-3.0-or-later',
  transformation: 'core/pattern/tonal/webaudio/superdough entries; noAutocomplete, superdirtOnly and CodeMirror entries removed; HTML prose converted to structured plain text with entities decoded; Strudel code examples preserved verbatim; types, tags, returns and examples bounded',
  entries: filtered,
};

fs.mkdirSync(path.dirname(TARGET), { recursive: true });
fs.writeFileSync(TARGET, JSON.stringify(result) + '\n', 'utf8');
console.log(`Wrote ${filtered.length} reference entries to ${path.relative(ROOT, TARGET)}`);
