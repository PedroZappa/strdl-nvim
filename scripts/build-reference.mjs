#!/usr/bin/env node
/**
 * Build the offline editor reference dataset from vendored Strudel docs.
 *
 * Reads the vendored `live-docs.json`, keeps editor-relevant packages, converts
 * HTML prose to bounded plain text while preserving Strudel code examples, and
 * writes `lua/strdl/data/reference.json` for the sidebar and completion data.
 * Opt-in developer generator: never called from setup() or any check/verify gate.
 *
 * @module scripts/build-reference
 */
// Build the offline editor reference dataset from the vendored Strudel docs
// dataset. Opt-in only: never called from setup() or gates.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Absolute paths for this generator's input and output.
 *
 * ROOT is the repository root, SOURCE is the vendored `live-docs.json` dataset,
 * and TARGET is the generated `reference.json` data file.
 */
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = path.join(ROOT, 'runtime-helper', 'public', 'vendor', '@strudel',
  'reference', 'dist', 'live-docs.json');
const TARGET = path.join(ROOT, 'lua', 'strdl', 'data', 'reference.json');

/**
 * Parsed vendored docs dataset.
 *
 * Loaded synchronously from SOURCE during module evaluation and validated as
 * an array; a missing or malformed file throws before any filtering occurs.
 */
const entries = JSON.parse(fs.readFileSync(SOURCE, 'utf8'));
if (!Array.isArray(entries)) {
  throw new Error('vendored Strudel docs data is not an array');
}

// The docs mix editor-only widgets, superdirt-only controls and internal
// helpers. Only editor-relevant packages are kept; see ADR-0039 and
// vendor/@strudel/reference/PROVENANCE.md.
/**
 * Strudel packages retained for the editor reference.
 *
 * Editor-only widgets, Superdirt-only controls and internal helpers are dropped.
 * See ADR-0039 and vendor/@strudel/reference/PROVENANCE.md for the rationale.
 */
const ALLOWED_PACKAGES = new Set([
  'core', 'pattern', 'tonal', 'webaudio', 'superdough',
]);
/**
 * Bounds applied while normalising each docs entry.
 *
 * Caps keep the generated dataset small and predictable: four examples, eight
 * params, eight synonyms, six tags, two return types, and 600 characters of
 * normalised text per prose or code field.
 */
const MAX_EXAMPLES = 4;
const MAX_PARAMS = 8;
const MAX_SYNONYMS = 8;
const MAX_TAGS = 6;
const MAX_RETURNS = 2;
const MAX_TEXT = 600;
/**
 * Filename-to-display-category map for the reference browser.
 *
 * Filenames absent from this map fall back to a package-derived category.
 */
const CATEGORIES = {
  'controls.mjs': 'Controls',
  'pattern.mjs': 'Pattern',
  'signal.mjs': 'Signal',
  'tonal.mjs': 'Tonal',
  'webaudio.mjs': 'Web Audio',
  'superdough.mjs': 'Samples',
  'sampler.mjs': 'Samples',
};

/**
 * Extract the Strudel package name from a docs entry's source path.
 *
 * Finds the `packages` path segment and returns the segment immediately after
 * it. Returns '' when the path is missing or has no `packages` segment; no
 * other field of `entry` is consulted.
 *
 * @param {object} entry - Vendored docs entry with optional `meta.path`.
 * @returns {string} Package directory name, or '' when not derivable.
 * @private
 */
function package_of(entry) {
  const parts = String(entry?.meta?.path ?? '').split('/');
  const index = parts.indexOf('packages');
  return index >= 0 ? parts[index + 1] : '';
}

// Sentinel for a paragraph boundary. It cannot occur in the source text.
/**
 * Paragraph sentinel used while converting HTML prose.
 *
 * The control character cannot appear in source text. plain() substitutes it
 * for closing block tags, splits on it, then removes it from the output.
 */
const PARAGRAPH = '\u0001';

// Prose from the REPL docs is rendered HTML. Convert it to plain text while
// keeping its shape: closing block tags end a paragraph, list items and <br>
// get their own lines, inline tags vanish without adding spaces (so
// `<code>c</code>, <code>bb</code>` becomes `c, bb`), and entities are decoded.
// Bound after conversion so tag-heavy text is not cut off in mid-tag.
/**
 * Convert REPL prose HTML into bounded plain text.
 *
 * Normalises escaped newlines, turns closing block tags into paragraph breaks,
 * gives list items and <br> their own lines, strips inline tags without adding
 * spaces (so `<code>c</code>, <code>bb</code>` becomes `c, bb`), decodes common
 * entities, trims whitespace, and bounds the result to MAX_TEXT characters after
 * conversion so tag-heavy text is not cut off mid-tag. Non-string input yields ''.
 *
 * @param {*} value - Raw HTML prose from the docs dataset.
 * @returns {string} Plain text with blank lines between paragraphs.
 * @private
 */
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
/**
 * Normalise a Strudel code example without stripping its syntax.
 *
 * Only escaped newlines are expanded, then the text is trimmed and bounded to
 * MAX_TEXT. HTML conversion is deliberately avoided because pattern syntax such
 * as `<0 1>` would be erased by the prose converter. Non-string input yields ''.
 *
 * @param {*} value - Raw example source from the docs dataset.
 * @returns {string} Code example bounded to MAX_TEXT characters.
 * @private
 */
function code(value) {
  if (typeof value !== 'string') {
    return '';
  }
  return value.replace(/\\n/g, '\n').trim().slice(0, MAX_TEXT);
}

/**
 * Collect lower-cased tag names from a docs entry.
 *
 * Accepts both plain string tags and objects carrying a `title`; non-string
 * values without a title become ''. A non-array `tags` field is treated as empty.
 *
 * @param {object} entry - Docs entry with an optional `tags` array.
 * @returns {string[]} Lower-cased tag names, possibly including ''.
 * @private
 */
function tag_names(entry) {
  return (Array.isArray(entry.tags) ? entry.tags : [])
    .map((tag) => String(typeof tag === 'string' ? tag : (tag?.title ?? '')).toLowerCase());
}

/**
 * Decide whether a docs entry must be dropped from the reference data.
 *
 * Entries tagged `noautocomplete` or `superdirtonly` are excluded because they
 * are editor-irrelevant or Superdirt-only. Tag comparison is case-insensitive.
 *
 * @param {object} entry - Docs entry to test.
 * @returns {boolean} True when the entry should be omitted.
 * @private
 */
function is_excluded(entry) {
  const names = tag_names(entry);
  return names.includes('noautocomplete') || names.includes('superdirtonly');
}

/**
 * Render a docs type descriptor into a compact union string.
 *
 * Keeps at most four string names and joins them with ' | '. Missing or
 * non-string names are discarded, so an unusable type yields '' and callers can
 * filter it out.
 *
 * @param {object} type - Type descriptor with an optional `names` array.
 * @returns {string} Up to four type names joined by ' | ', or ''.
 * @private
 */
function type_names(type) {
  return (Array.isArray(type?.names) ? type.names : [])
    .filter((name) => typeof name === 'string' && name !== '')
    .slice(0, 4)
    .join(' | ');
}

/**
 * Normalised reference entry written to `reference.json`.
 *
 * Built by the filtering loop from a vendored docs entry. Prose and code are
 * bounded, params/tags/examples/synonyms/returns are capped, and `source` and
 * `category` are derived from package and filename.
 *
 * @typedef {object} ReferenceEntry
 * @property {string} name - Function name, at most 64 characters.
 * @property {string} longname - Fully qualified name, or `name` when absent.
 * @property {string} description - Plain-text prose from the docs.
 * @property {Array<{name: string, type: string, description: string}>} params - Documented parameters.
 * @property {string[]} examples - Strudel code examples preserved verbatim.
 * @property {string[]} synonyms - Alternative names for the function.
 * @property {string[]} tags - Lower-cased tags, exclusions removed.
 * @property {string[]} returns - Return type names.
 * @property {string} source - `package/filename` provenance string.
 * @property {string} category - Display category such as Controls or Pattern.
 */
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

/**
 * Output envelope serialised to TARGET.
 *
 * Carries a schema `version`, provenance fields describing the upstream dataset
 * and its license, a human-readable transformation summary, and the filtered
 * entries. Written as one line of JSON with a trailing newline.
 */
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
