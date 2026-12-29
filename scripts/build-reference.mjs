#!/usr/bin/env node
/**
 * Build the offline editor reference dataset from canonical Atlas exports.
 *
 * Reads `strudel-atlas/generated/live-docs-normalized.json` for normalized
 * upstream prose and `strudel-atlas/generated/dataset.json` for mini-notation
 * operator records, then adds editor-owned visual widget, send-surface and
 * runtime fact overlays. Opt-in developer generator: never called from
 * setup() or any check/verify gate. See ADR-0086.
 *
 * @module scripts/build-reference
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { cyan, green } from './wizard-colors.mjs';

/**
 * Absolute paths for this generator's canonical inputs and outputs.
 *
 * ATLAS_ROOT can be overridden with STRDL_ATLAS_ROOT for non-sibling checkouts.
 */
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ATLAS_ROOT = process.env.STRDL_ATLAS_ROOT
  || path.resolve(ROOT, '..', 'strudel-atlas');
const NORMALIZED = path.join(ATLAS_ROOT, 'generated', 'live-docs-normalized.json');
const ATLAS_DATASET = path.join(ATLAS_ROOT, 'generated', 'dataset.json');
const ATLAS_META = path.join(ATLAS_ROOT, 'generated', 'dataset.meta.json');
const EDITOR_FACTS = path.join(ROOT, 'scripts', 'data', 'editor-runtime-facts.json');
const TARGET = path.join(ROOT, 'lua', 'strdl', 'data', 'reference.json');

/**
 * Read and parse a required JSON input with a clear diagnostic.
 *
 * @param {string} file - Absolute JSON path.
 * @returns {any} Parsed JSON value.
 */
function read_json(file) {
  if (!fs.existsSync(file)) {
    throw new Error(`required input missing: ${file}`);
  }
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

const normalized = read_json(NORMALIZED);
const atlasDataset = read_json(ATLAS_DATASET);
const atlasMeta = read_json(ATLAS_META);
const editorRuntimeFacts = read_json(EDITOR_FACTS);
if (!Array.isArray(normalized) || !Array.isArray(atlasDataset)
  || !Array.isArray(editorRuntimeFacts)) {
  throw new Error('reference inputs must be JSON arrays');
}

/**
 * Editor-side prose overrides for upstream entries whose official description
 * does not document the plugin's bounded runtime behaviour (ADR-0074/0076).
 *
 * @type {Record<string, {description: string, category?: string}>}
 */
const EDITOR_OVERRIDES = {
  websocket: {
    description: 'Connects to a ws: or wss: server and returns the latest '
      + 'JSON message as a signal pattern. Disabled by default: set '
      + 'runtime.network.websocket = true to enable external WebSocket '
      + 'sources (ADR-0076). Use single-quoted URLs, e.g. '
      + "websocket('ws://127.0.0.1:3000/state').note('c4'), because double-quoted "
      + 'strings are parsed as mini-notation. Bounded to 8 addresses, 64 KiB '
      + 'messages, 5 reconnects, with sockets closed on stop, hush and '
      + 're-evaluation.',
    category: 'Runtime',
  },
  print: {
    description: 'Prints event values to bounded :StrdlLogs lines with the '
      + 'strdl_print log code. Both print() and _print() use a log sink in '
      + 'strdl.nvim: no inline text widget, managed window or canvas is created. '
      + 'Options round (default 4), padding (default 3) and maxLines '
      + '(default 500) are accepted; upstream logger deduplication may collapse '
      + 'identical lines emitted within 250 ms (R-132, ADR-0074).',
  },
};

/**
 * Map Atlas mini-notation operator IDs to editor reference names and symbols.
 *
 * Prose and examples come from Atlas; only display naming and symbol aliases
 * are editor-specific.
 *
 * @type {Record<string, [string, string[]]>}
 */
const MINI_NAMES = {
  'operator.mini.rest': ['mini_rest', ['~', '-']],
  'operator.mini.multiplication': ['mini_fast', ['*']],
  'operator.mini.division': ['mini_slow', ['/']],
  'operator.mini.elongation': ['mini_weight', ['@', '_']],
  'operator.mini.replication': ['mini_replicate', ['!']],
  'operator.mini.degrade': ['mini_degrade', ['?']],
  'operator.mini.parallel': ['mini_parallel', [',']],
  'operator.mini.alternate': ['mini_choice', ['|']],
  'operator.mini.tail': ['mini_tail', [':']],
  'operator.mini.range': ['mini_range', ['..']],
  'operator.mini.feet': ['mini_feet', ['.']],
  'operator.mini.euclidean': ['mini_euclid', ['(3,8)']],
  'operator.mini.grouping': ['mini_subsequence', ['[]']],
  'operator.mini.alternation': ['mini_alternation', ['<>']],
  'operator.mini.polymeter': ['mini_polymeter', ['{}%', '<>*']],
  'operator.mini.step-marker': ['mini_step_marker', ['^']],
};

/** @type {any[]} */
const miniEntries = [];
for (const entity of atlasDataset) {
  const row = MINI_NAMES[entity.id];
  if (!row) continue;
  const [name, symbols] = row;
  miniEntries.push({
    name,
    longname: `mini:${name}`,
    description: String(entity.description || entity.semantics || ''),
    params: [],
    examples: (entity.examples || []).slice(0, 4)
      .map((/** @type {any} */ e) => String(e.code || ''))
      .filter((/** @type {string} */ example) => example !== ''),
    synonyms: symbols,
    tags: ['mini-notation', 'syntax'],
    returns: [],
    source: `strudel-atlas/${entity.id}`,
    category: 'Pattern',
  });
}
if (miniEntries.length !== Object.keys(MINI_NAMES).length) {
  throw new Error(`expected ${Object.keys(MINI_NAMES).length} Atlas mini rows, got ${miniEntries.length}`);
}

const filtered = normalized.map((entry) => {
  const override = EDITOR_OVERRIDES[entry.name];
  return override ? { ...entry, ...override } : entry;
});

const SEND_SURFACE_ENTRIES = [
  {
    name: 'midi',
    longname: 'Pattern#midi',
    description: 'Upstream SuperDirt/CodeMirror MIDI send method shown in older examples. Not available at the pinned @strudel/web@1.4.0: the bundle exports midiport, midichan, midicmd, control, ccn, ccv, nrpnn, nrpv, progNum, sysex, midibend and miditouch, but not .midi(), so evaluating .midi() fails with "midi is not a function". WebMIDI access is opt-in via :StrdlConfigureMidi and defaults off.',
    params: [],
    examples: [],
    synonyms: [],
    tags: ['external_io', 'unavailable'],
    returns: [],
    source: 'core/controls.mjs (@strudel/web@1.4.0 pinned bundle audit)',
    category: 'Controls',
  },
  {
    name: 'osc',
    longname: 'Pattern#osc',
    description: 'Upstream SuperDirt/OSC send method shown in older examples. Not available at the pinned @strudel/web@1.4.0: the bundle exports oschost/oscport but not .osc(), so evaluating .osc() fails with "osc is not a function". The helper WebSocket OSC path via :StrdlConfigureOsc is a separate, opt-in transport.',
    params: [],
    examples: [],
    synonyms: [],
    tags: ['external_io', 'unavailable'],
    returns: [],
    source: 'core/controls.mjs (@strudel/web@1.4.0 pinned bundle audit)',
    category: 'Controls',
  },
];


const VISUAL_WIDGET_ENTRIES = [
  {
    name: '_pianoroll',
    longname: 'Pattern#_pianoroll',
    description: 'Renders the pattern as a piano roll in an inline canvas below the source line. strdl.nvim paints the pinned @strudel/draw canvas and places it with vim.ui.img; run :StrdlVisual on first, because evaluation is audio-only while visuals are off. cycles, playhead and overscan size the query window; hideNegative drops negative-onset haps.',
    params: [
      { name: 'cycles', type: 'number', description: 'Total cycles shown, default 4.' },
      { name: 'playhead', type: 'number', description: 'Playhead position as a fraction of cycles, default 0.5.' },
      { name: 'overscan', type: 'number', description: 'Cycles added to both window ends, default 0.' },
      { name: 'hideNegative', type: 'boolean', description: 'Drop haps with a negative onset.' },
      { name: 'vertical', type: 'boolean', description: 'Draw the roll vertically.' },
      { name: 'flipTime', type: 'boolean', description: 'Reverse the time axis.' },
      { name: 'labels', type: 'boolean', description: 'Label note rows.' },
      { name: 'fold', type: 'number', description: 'Octave fold factor, default 1.' },
    ],
    examples: [
      'note("c4 e4 g4 b4")._pianoroll()',
      'note("c4 e4")._pianoroll({ cycles: 2, labels: 1 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_punchcard',
    longname: 'Pattern#_punchcard',
    description: 'Renders the pattern as a punch card in an inline canvas below the source line, reflecting transformations chained after the call. strdl.nvim paints the pinned @strudel/draw canvas and places it with vim.ui.img; run :StrdlVisual on first. cycles and playhead are no-ops here because the pinned painter fixes the timeframe.',
    params: [
      { name: 'fold', type: 'number', description: 'Octave fold factor, default 1.' },
      { name: 'cycles', type: 'number', description: 'No-op: the painter timeframe fixes the window.' },
      { name: 'playhead', type: 'number', description: 'No-op: the painter timeframe fixes the playhead.' },
      { name: 'hideNegative', type: 'boolean', description: 'Drop haps with a negative onset.' },
      { name: 'vertical', type: 'boolean', description: 'Draw the card vertically.' },
      { name: 'flipTime', type: 'boolean', description: 'Reverse the time axis.' },
      { name: 'labels', type: 'boolean', description: 'Label note rows.' },
    ],
    examples: [
      's("bd sd hh*2 cp")._punchcard()',
      'note("<c4 e4>*2")._punchcard({ fold: 1 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_spiral',
    longname: 'Pattern#_spiral',
    description: 'Renders the pattern as a spiral in an inline canvas below the source line. size sets the canvas dimension and stretch controls how far the spiral winds; the pinned @strudel/draw painter is captured by strdl.nvim and placed with vim.ui.img. Run :StrdlVisual on first.',
    params: [
      { name: 'size', type: 'number', description: 'Canvas size in pixels, default 275.' },
      { name: 'stretch', type: 'number', description: 'Turns the spiral winds, default 1.' },
      { name: 'thickness', type: 'number', description: 'Line thickness in pixels.' },
      { name: 'steady', type: 'number', description: 'Steady rotation multiplier, default 1.' },
      { name: 'fade', type: 'boolean', description: 'Fade distant segments, default true.' },
      { name: 'inset', type: 'number', description: 'Radial inset in pixels, default 3.' },
      { name: 'playheadColor', type: 'string', description: 'Colour of the playhead marker.' },
    ],
    examples: [
      'note("<c4 e4 g4 b4>*4")._spiral({ size: 275 })',
      's("bd*8")._spiral({ stretch: 2 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_scope',
    longname: 'Pattern#_scope',
    description: 'Renders an analyser-backed time-domain waveform in an inline canvas below the source line. strdl.nvim samples the hidden engine analyser and paints a bounded frame with vim.ui.img; run :StrdlVisual on first. A silent analyser produces no frame.',
    params: [
      { name: 'width', type: 'number', description: 'Canvas width in pixels, default 500.' },
      { name: 'height', type: 'number', description: 'Canvas height in pixels, default 60.' },
      { name: 'pos', type: 'number', description: 'Waveform position, default 0.5.' },
      { name: 'scale', type: 'number', description: 'Waveform amplitude scale, default 1.' },
    ],
    examples: [
      'note("c4 e4").gain(0.02)._scope()',
      's("bd sd").gain(0.02)._scope({ width: 500, height: 60 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_spectrum',
    longname: 'Pattern#_spectrum',
    description: 'Renders an analyser-backed frequency spectrum in an inline canvas below the source line. strdl.nvim samples the hidden engine analyser and paints a bounded frame with vim.ui.img; run :StrdlVisual on first. A silent analyser produces no frame.',
    params: [
      { name: 'size', type: 'number', description: 'Canvas size in pixels, default 200.' },
      { name: 'smooth', type: 'number', description: 'Smoothing applied to the spectrum.' },
    ],
    examples: [
      'note("c4 e4").gain(0.02)._spectrum()',
      's("bd*8").gain(0.02)._spectrum()',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_pitchwheel',
    longname: 'Pattern#_pitchwheel',
    description: 'Renders pitch classes as a wheel in an inline canvas below the source line using the pinned @strudel/draw painter. mode selects flake or polygon; root, edo, thickness and margin shape the wheel. strdl.nvim places the frame with vim.ui.img; run :StrdlVisual on first.',
    params: [
      { name: 'mode', type: 'string', description: 'flake or polygon.' },
      { name: 'root', type: 'number', description: 'Root note in [0, 127].' },
      { name: 'edo', type: 'number', description: 'Notes per octave in [1, 24].' },
      { name: 'thickness', type: 'number', description: 'Wheel thickness in [1, 200].' },
      { name: 'hapRadius', type: 'number', description: 'Hap marker radius in [1, 64].' },
      { name: 'margin', type: 'number', description: 'Canvas margin in [0, 100].' },
      { name: 'hapcircles', type: 'boolean', description: 'No-op in a refresh-only frame.' },
      { name: 'circle', type: 'boolean', description: 'Draw the outer circle.' },
    ],
    examples: [
      'note("<c4 e4 g4 b4>*2")._pitchwheel({ mode: "flake" })',
      'note("c3 e3 g3")._pitchwheel({ edo: 12, root: 60 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
  {
    name: '_animate',
    longname: 'Pattern#_animate',
    description: 'Plugin-only visual marker that captures one animated canvas frame below the source line. Unlike the upstream full-screen animation loop, strdl.nvim removes the marker before evaluation and paints a single frame with vim.ui.img. smear blends successive frames into [0, 1]; run :StrdlVisual on first.',
    params: [
      { name: 'smear', type: 'number', description: 'Frame blend in [0, 1], default 0.5.' },
    ],
    examples: [
      'note("c4 e4 g4 b4")._animate({ smear: 0.5 })',
    ],
    synonyms: [],
    tags: ['visualization', 'inline', 'widget', 'plugin'],
    returns: ['Pattern'],
    source: 'strdl/visual.mjs',
    category: 'Visual',
  },
];


// Editor-owned overlays are appended after Atlas prose, so every generated
// entry has one canonical provenance chain (ADR-0086).
const existingNames = new Set(filtered.map((entry) => entry.name));
for (const fact of editorRuntimeFacts) {
  if (!existingNames.has(fact.name)) {
    filtered.push(fact);
    existingNames.add(fact.name);
  }
}
for (const entry of miniEntries) {
  if (!existingNames.has(entry.name)) {
    filtered.push(entry);
    existingNames.add(entry.name);
  }
}
for (const entry of [...VISUAL_WIDGET_ENTRIES, ...SEND_SURFACE_ENTRIES]) {
  if (!existingNames.has(entry.name)) {
    filtered.push(entry);
    existingNames.add(entry.name);
  }
}

/**
 * Output envelope serialised to TARGET.
 *
 * Carries a schema `version`, provenance fields describing the Atlas dataset
 * version and editor-owned overlays, and the filtered entries. Written as
 * indented JSON with a trailing newline.
 */
const result = {
  version: 2,
  source: `strudel-atlas ${String(atlasMeta.dataset_version || 'unknown')} generated exports + strdl.nvim editor-owned facts`,
  license: 'AGPL-3.0-or-later',
  transformation: 'canonical upstream prose and bounded params/examples/tags/returns from strudel-atlas generated/live-docs-normalized.json (single owner of HTML normalization); mini-notation operator prose and examples from strudel-atlas generated/dataset.json operator.mini.* records; editor-owned websocket/print prose overrides (ADR-0074/0076), visual widget entries, pinned send-surface notes and runtime facts from scripts/data/editor-runtime-facts.json; see ADR-0086',
  entries: filtered,
};

fs.mkdirSync(path.dirname(TARGET), { recursive: true });
fs.writeFileSync(TARGET, JSON.stringify(result, null, 2) + '\n', 'utf8');
console.log(`${green('Wrote')} ${filtered.length} reference entries to ${cyan(path.relative(ROOT, TARGET))}`);

/**
 * Shared option-key schema for editor-side completion inside `{ ... }`.
 *
 * Visual widget methods come from the curated `VISUAL_WIDGET_ENTRIES` params,
 * keyed by both `_method` and bare `method` spellings. Every other method with
 * documented object-option params (`options.*`, `config.*`, `animateOptions.*`,
 * including Hydra's `initHydra`) gets its keys from the same offline reference
 * entries that drive hover docs, so one source of truth covers any call with
 * named parameters inside an options block.
 */
const WIDGET_OPTIONS_TARGET = path.join(ROOT, 'lua', 'strdl', 'data', 'widget-options.json');
/** @type {Set<string>} */
const OPTION_PARAM_ROOTS = new Set(['options', 'config', 'animateOptions']);
/** @type {Record<string, Array<{label: string, detail: string, documentation: string}>>} */
const widgetOptions = {};
for (const entry of VISUAL_WIDGET_ENTRIES) {
  const options = entry.params.map((param) => ({
    label: param.name,
    detail: param.type,
    documentation: param.description,
  }));
  widgetOptions[entry.name] = options;
  const alias = entry.name.startsWith('_') ? entry.name.slice(1) : `_${entry.name}`;
  widgetOptions[alias] = options;
}
for (const entry of filtered) {
  if (widgetOptions[entry.name]) continue;
  /** @type {Array<{label: string, detail: string, documentation: string}>} */
  const options = [];
  const seen = new Set();
  for (const param of entry.params) {
    const dot = param.name.indexOf('.');
    if (dot <= 0) continue;
    const root = param.name.slice(0, dot);
    const label = param.name.slice(dot + 1);
    if (!OPTION_PARAM_ROOTS.has(root) || label === '' || seen.has(label)) continue;
    seen.add(label);
    options.push({
      label,
      detail: param.type || 'any',
      documentation: param.description || '',
    });
  }
  if (options.length > 0) widgetOptions[entry.name] = options;
}
fs.writeFileSync(WIDGET_OPTIONS_TARGET,
  JSON.stringify({
    version: 1,
    source: 'strdl/visual.mjs + Atlas-derived reference.json option params',
    entries: widgetOptions,
  }, null, 2) + '\n',
  'utf8');
console.log(`${green('Wrote')} ${Object.keys(widgetOptions).length} widget option sets to ${cyan(path.relative(ROOT, WIDGET_OPTIONS_TARGET))}`);
