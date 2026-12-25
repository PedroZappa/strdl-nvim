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
import { cyan, green } from './wizard-colors.mjs';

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
 * Metadata block of a vendored docs entry.
 *
 * @typedef {object} DocsMeta
 * @property {string} [path] - Source path used to derive the package name.
 * @property {string} [filename] - Source filename used for the category.
 */
/**
 * A tag value: either a plain string or an object with a `title`.
 *
 * @typedef {object} DocsTag
 * @property {string} [title] - Human-readable tag title.
 */
/**
 * Type descriptor carrying candidate type names.
 *
 * @typedef {object} DocsType
 * @property {string[]} [names] - Candidate type names.
 */
/**
 * A documented parameter of a vendored docs entry.
 *
 * @typedef {object} DocsParam
 * @property {string} [name] - Parameter name.
 * @property {DocsType} [type] - Documented type descriptor.
 * @property {string} [description] - Plain-text parameter description.
 */
/**
 * A documented return value of a vendored docs entry.
 *
 * @typedef {object} DocsReturn
 * @property {DocsType} [type] - Documented type descriptor.
 */
/**
 * Raw shape of one vendored docs entry.
 *
 * @typedef {object} DocsEntry
 * @property {string} [name] - Function name.
 * @property {string} [longname] - Fully qualified name.
 * @property {string} [description] - HTML prose description.
 * @property {DocsParam[]} [params] - Documented parameters.
 * @property {string[]} [examples] - Code examples.
 * @property {string[]} [synonyms] - Alternative names.
 * @property {Array<string|DocsTag>} [tags] - Tag values.
 * @property {DocsReturn[]} [returns] - Documented return values.
 * @property {DocsMeta} [meta] - Source metadata.
 */
/**
 * Parsed vendored docs dataset.
 *
 * Loaded synchronously from SOURCE during module evaluation and validated as
 * an array; a missing or malformed file throws before any filtering occurs.
 *
 * @type {DocsEntry[]}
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
  'core', 'pattern', 'tonal', 'webaudio', 'superdough', 'draw',
  'xen', 'mini', 'edo', 'websocket',
]);
/**
 * Upstream names excluded by scope rather than by tag.
 *
 * `print` is included since R-132 / ADR-0074: both `print()` and `_print()` are
 * routed to bounded `:StrdlLogs` lines without a managed window or text canvas.
 * `markcss` remains excluded as a CodeMirror-only CSS widget.
 */
const EXCLUDED_NAMES = new Set();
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
/** @type {Record<string, string>} */
const CATEGORIES = {
  'controls.mjs': 'Controls',
  'pattern.mjs': 'Pattern',
  'signal.mjs': 'Signal',
  'tonal.mjs': 'Tonal',
  'webaudio.mjs': 'Web Audio',
  'superdough.mjs': 'Samples',
  'sampler.mjs': 'Samples',
  'pianoroll.mjs': 'Visual',
  'pitchwheel.mjs': 'Visual',
  'spiral.mjs': 'Visual',
  'time-structure.mjs': 'Pattern',
  'operators.mjs': 'Pattern',
  'stepwise.mjs': 'Pattern',
  'pick.mjs': 'Pattern',
  'composers.mjs': 'Pattern',
  'values.mjs': 'Pattern',
  'value.mjs': 'Pattern',
  'misc.mjs': 'Pattern',
  'euclid.mjs': 'Pattern',
  'mini.mjs': 'Pattern',
  'edo.mjs': 'Pattern',
  'hap.mjs': 'Pattern',
  'register.mjs': 'Pattern',
  'atoms.mjs': 'Signal',
  'voicings.mjs': 'Tonal',
  'tune.mjs': 'Tonal',
  'xen.mjs': 'Tonal',
  'wavetable.mjs': 'Samples',
  'worklets.mjs': 'Web Audio',
  'reverbGen.mjs': 'Web Audio',
  'ola-processor.js': 'Web Audio',
};

/**
 * Runtime and Hydra facts sourced from the pinned LSP fact documents.
 *
 * The published `strudel-lsp-server@1.5.0` ships provenance-tagged facts for
 * names injected into the REPL evaluation scope rather than declared in the
 * `@strudel/reference` dataset. Descriptions and signatures below are copied
 * from `languageDatabase/hydra.js` and `languageDatabase/strudelRuntime.js`;
 * the `source` field records both the LSP document and its upstream source.
 * `_scope` and `_spectrum` already have curated Visual entries and are not
 * duplicated here. ADR-0039 owns the provenance rule.
 *
 * @type {ReferenceEntry[]}
 */
const LSP_FACT_ENTRIES = [
  {
    name: 'initHydra',
    longname: 'initHydra',
    description: 'Initialises Hydra inside a Strudel buffer. Pinned option keys include detectAudio, feedStrudel, src, contextType, pixelRatio and pixelated. This fact does not claim that Hydra is running.',
    params: [
      { name: 'options', type: 'object', description: 'Pinned option keys include detectAudio, feedStrudel, src, contextType, pixelRatio and pixelated.' },
      { name: 'options.detectAudio', type: 'boolean', description: 'Enable Hydra audio capture; default false.' },
      { name: 'options.feedStrudel', type: 'boolean', description: 'Feed the Strudel draw canvas into Hydra; default false.' },
      { name: 'options.src', type: 'string', description: 'Hydra synth module URL; default https://unpkg.com/hydra-synth.' },
      { name: 'options.contextType', type: 'string', description: 'Canvas context type, webgl or 2d; default webgl.' },
      { name: 'options.pixelRatio', type: 'number', description: 'Canvas pixel ratio; default 1.' },
      { name: 'options.pixelated', type: 'boolean', description: 'Disable canvas smoothing; default true.' },
    ],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'hydra'],
    returns: [],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/hydra.js (@strudel/hydra@1.2.6 hydra.mjs:7)',
    category: 'Hydra',
  },
  {
    name: 'clearHydra',
    longname: 'clearHydra',
    description: 'Tears down the current Hydra instance and restores Strudel globals such as `shape`.',
    params: [],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'hydra'],
    returns: [],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/hydra.js (@strudel/hydra@1.2.6 hydra.mjs:38)',
    category: 'Hydra',
  },
  {
    name: 'H',
    longname: 'H',
    description: 'Bridge from a Strudel pattern into Hydra. `H(pattern)` accepts a Strudel-pattern argument; the language server does not evaluate it.',
    params: [{ name: 'pattern', type: 'Pattern', description: 'Strudel-pattern argument.' }],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'hydra'],
    returns: [],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/hydra.js (@strudel/hydra@1.2.6 hydra.mjs:49)',
    category: 'Hydra',
  },
  ...['o0', 'o1', 'o2', 'o3'].map((name, index) => ({
    name,
    longname: name,
    description: index === 0
      ? 'Hydra output source. `o0` is the default target of `.out()`.'
      : 'Hydra output source.',
    params: [],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'hydra'],
    returns: [],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/hydra.js (hydra-synth@1.4.0 src/hydra-synth.js:360; src/eval-sandbox.js:16)',
    category: 'Hydra',
  })),
  {
    name: 'setCps',
    longname: 'setCps',
    description: 'Sets the global tempo of a Strudel REPL session. Injected into the evaluation scope at runtime; this fact does not claim that the REPL is running.',
    params: [{ name: 'cps', type: 'number | Pattern', description: 'cps: number | Pattern' }],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'time'],
    returns: [],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/strudelRuntime.js (@strudel/repl@1.3.0 dist/index.js evalScope)',
    category: 'Runtime',
  },
  {
    name: 's_polymeter',
    longname: 's_polymeter',
    description: 'Polyrhythmic layering helper exported by the Strudel REPL bundle. The bundle aliases the `polymeter` Pattern method to this name.',
    params: [{ name: '...patterns', type: 'Pattern[]', description: '...patterns: Pattern[]' }],
    examples: [],
    synonyms: [],
    tags: ['runtime-injected', 'pattern'],
    returns: ['Pattern'],
    source: 'strudel-lsp-server@1.5.0 languageDatabase/strudelRuntime.js (@strudel/web@1.3.0 dist/index.mjs:2496)',
    category: 'Runtime',
  },
];

/**
 * Pinned-bundle send-surface facts curated from the local bundle audit.
 *
 * These were added to the generated artifact on 2026-12-19 but were missing
 * from this script, so an explicit refresh would silently drop them. Keeping
 * them here makes regeneration deterministic and preserves the documented
 * distinction between the reachable MIDI/OSC address controls and the
 * unavailable `.midi()` / `.osc()` send methods at @strudel/web@1.4.0.
 * See docs/USER_MANUAL.md section 10.1 for the pinned send surface.
 *
 * @type {ReferenceEntry[]}
 */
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

/**
 * Curated reference entries for the seven inline visual widget methods.
 *
 * The pinned Strudel REPL registers the six `_`-prefixed chain methods, and
 * strdl.nvim adds the `_animate` marker; none is described in the upstream
 * live-docs dataset, so they are maintained here rather than derived from
 * vendored prose. They are the calls the image-only inline path detects and
 * paints, so the offline catalogue should document them. The `strdl/` source
 * prefix marks them as plugin-curated and keeps the excluded-package check on
 * upstream data intact. See ADR-0039 and the Visual reference item in ROADMAP.md.
 *
 * @type {ReferenceEntry[]}
 */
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

/**
 * Extract the Strudel package name from a docs entry's source path.
 *
 * Finds the `packages` path segment and returns the segment immediately after
 * it. Returns '' when the path is missing or has no `packages` segment; no
 * other field of `entry` is consulted.
 *
 * @param {DocsEntry} entry - Vendored docs entry with optional `meta.path`.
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

/**
 * Line-break sentinel for hard breaks inside a paragraph.
 *
 * `<br>`, `<li>` and closing list tags produce a real line break. The source's
 * own newlines are just JSDoc soft wraps and must become spaces, so only the
 * hard breaks are substituted with this sentinel before soft wraps collapse.
 */
const LINE = '\u0002';

// Prose from the REPL docs is rendered HTML. Convert it to plain text while
// keeping its shape: closing block tags end a paragraph, list items, <br> and
// closing list tags get their own lines, source soft wraps join into spaces,
// inline tags vanish without adding spaces (so `<code>c</code>, <code>bb</code>`
// becomes `c, bb`), and entities are decoded. Bound after conversion so
// tag-heavy text is not cut off in mid-tag.
/**
 * Convert REPL prose HTML into bounded plain text.
 *
 * Turns closing block tags into paragraph breaks, gives list items, <br> and
 * closing list tags their own lines, joins the source's JSDoc soft wraps with
 * spaces so a sentence is never broken mid-paragraph, strips inline tags
 * without adding spaces (so `<code>c</code>, <code>bb</code>` becomes
 * `c, bb`), decodes common entities, trims whitespace, and bounds the result to
 * MAX_TEXT characters after conversion so tag-heavy text is not cut off
 * mid-tag. Non-string input yields ''.
 *
 * @param {unknown} value - Raw HTML prose from the docs dataset.
 * @returns {string} Plain text with blank lines between paragraphs.
 * @private
 */
function plain(value) {
  if (typeof value !== 'string') {
    return '';
  }
  const normalized = value
    .replace(/\\n/g, '\n')
    .replace(/<br\s*\/?>/gi, LINE)
    .replace(/<\/(p|div|h[1-6]|blockquote|pre)\s*>/gi, PARAGRAPH)
    .replace(/<(ul|ol)\b[^>]*>/gi, '')
    .replace(/<\/(ul|ol)\b[^>]*>/gi, LINE)
    .replace(/<li\b[^>]*>/gi, LINE)
    .replace(/<\/li\b[^>]*>/gi, '')
    .replace(/<[^>]*>/g, '')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#(?:39|x27);|&apos;/gi, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/[\r\n]+/g, ' ')
    .replace(/[ \t]+/g, ' ');

  const lines = [];
  for (const block of normalized.split(PARAGRAPH)) {
    const blockLines = block
      .split(LINE)
      .map((line) => line.trim())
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
 * @param {unknown} value - Raw example source from the docs dataset.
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
 * @param {DocsEntry} entry - Docs entry with an optional `tags` array.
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
 * @param {DocsEntry} entry - Docs entry to test.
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
 * @param {DocsType|undefined} type - Type descriptor with an optional `names` array.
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
  if (name === '' || name.length > 64 || EXCLUDED_NAMES.has(name)) {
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
  if (item.name === 'websocket') {
    item.description = 'Connects to a ws: or wss: server and returns the latest '
      + 'JSON message as a signal pattern. Disabled by default: set '
      + 'runtime.network.websocket = true to enable external WebSocket '
      + 'sources (ADR-0076). Use single-quoted URLs, e.g. '
      + "websocket('ws://127.0.0.1:3000/state').note('c4'), because double-quoted "
      + 'strings are parsed as mini-notation. Bounded to 8 addresses, 64 KiB '
      + 'messages, 5 reconnects, with sockets closed on stop, hush and '
      + 're-evaluation.';
    item.category = 'Runtime';
  }
  if (item.name === 'print') {
    item.description = 'Prints event values to bounded :StrdlLogs lines with the '
      + 'strdl_print log code. Both print() and _print() use a log sink in '
      + 'strdl.nvim: no inline text widget, managed window or canvas is created. '
      + 'Options round (default 4), padding (default 3) and maxLines '
      + '(default 500) are accepted; upstream logger deduplication may collapse '
      + 'identical lines emitted within 250 ms (R-132, ADR-0074).';
  }
  filtered.push(item);
}

/**
 * Curated mini-notation operator entries derived from the official
 * https://strudel.cc/learn/mini-notation reference and the LSP 1.6.0
 * `miniNotation/documentation.js` token catalogue. These fill the upstream
 * JSDoc dataset's gap on mini-notation syntax.
 *
 * @type {ReferenceEntry[]}
 */
/** @type {Array<[string, string[], string, string]>} */
const MINI_NOTATION_ROWS = [
  ['mini_rest', ['~', '-'], 'Silence for one event slot; `~` and `-` are equivalent.', 'sound("bd - ~ sd")'],
  ['mini_fast', ['*'], 'Speed up: `a*3` plays `a` three times in one slot; the amount may be patterned.', 's("bd casio*3")'],
  ['mini_slow', ['/'], 'Slow down: `a/2` stretches `a` over two cycles.', 'chord("<F Eb Bb F>/2")'],
  ['mini_weight', ['@', '_'], 'Elongation: `a@3` gives three times the duration; `@` / `@@` mean `@2` / `@3`, and `_` holds the previous event.', 'note("g1@3 _ <bb1 f1>@2")'],
  ['mini_replicate', ['!'], 'Replication: `a!3` repeats `a` three times without speeding up; `!` / `!!` mean `!2` / `!3`. Not velocity.', 'note("e!3 f")'],
  ['mini_degrade', ['?'], 'Seeded random deletion: `a?` drops with 50% probability, `a?0.8` with 80%, and extra `?` halve the keep probability.', 'note("[f4 f5 c5 a4]?0.2*4")'],
  ['mini_parallel', [','], 'Parallel stack: `a,b` plays both at the same time; inside `[]` it forms a chord.', 'note("<[g3,b3,e4]>")'],
  ['mini_choice', ['|'], 'Seeded random choice among alternatives per visit.', 'note("c4|e4|g4")'],
  ['mini_tail', [':'], 'Multiple values per event, e.g. sound:n:gain or control parameter lists.', 'sound("bd hh:1 hh:4:0.8")'],
  ['mini_range', ['..'], 'Inclusive numeric range between endpoints.', 'n("0 .. 4")'],
  ['mini_feet', ['.'], 'Feet shorthand: `a . b c` equals `a [b c]`; whitespace around `.` changes its meaning.', 's("a . b c")'],
  ['mini_euclid', ['(3,8)'], 'Euclidean rhythm `a(p,s[,rot])`: negative pulses invert, negative steps are legato.', 'sound("bd,rim(3,8,1)")'],
  ['mini_subsequence', ['[]'], 'Groups nested steps into one outer slot.', 'note("e5 [b4 c5] d5")'],
  ['mini_alternation', ['<>'], 'Plays one alternative per visit (one per cycle at the top level).', 'sound("<bd sd>")'],
  ['mini_polymeter', ['{}%', '<>*'], 'Layers patterns of different lengths at a shared step rate; `{...}%n` is deprecated in favour of `<...>*n`.', 'note("<d5 g4 e4>*8")'],
  ['mini_step_marker', ['^'], 'Marks the first step of a sequence for `_steps` timing.', 's("^[a b] c")'],
];
const MINI_NOTATION_ENTRIES = MINI_NOTATION_ROWS.map(([name, symbols, description, example]) => ({
  name,
  longname: `mini:${name}`,
  description,
  params: [],
  examples: [example],
  synonyms: symbols,
  tags: ['mini-notation', 'syntax'],
  returns: [],
  source: 'strudel/mini-notation.mjs',
  category: 'Pattern',
}));

// The curated visual widgets are not part of the upstream prose dataset, so
// append them after filtering rather than passing them through plain()/code().
/**
 * Curated 1.3/1.4 API facts derived from `strudel-lsp-server@1.7.0`
 * `languageDatabase/generated.js` (`strudel-1.3.0`), with upstream source in
 * each entry's `source` field. Kept in-tree so regeneration stays deterministic.
 *
 * @type {ReferenceEntry[]}
 */
const LSP_API_FACTS = JSON.parse(fs.readFileSync(
  path.join(ROOT, 'scripts', 'data', 'lsp-api-facts.json'), 'utf8'));
const existingNames = new Set(filtered.map((entry) => entry.name));
for (const fact of LSP_API_FACTS) {
  if (!existingNames.has(fact.name)) {
    filtered.push(fact);
  }
}
filtered.push(...MINI_NOTATION_ENTRIES);
filtered.push(...VISUAL_WIDGET_ENTRIES);
filtered.push(...LSP_FACT_ENTRIES);
filtered.push(...SEND_SURFACE_ENTRIES);

/**
 * Output envelope serialised to TARGET.
 *
 * Carries a schema `version`, provenance fields describing the upstream dataset
 * and its license, a human-readable transformation summary, and the filtered
 * entries. Written as indented JSON with a trailing newline.
 */
const result = {
  version: 2,
  source: 'strudel.cc live REPL docs (Strudel 1.3/1.4 family), fetched 2026-12-22',
  license: 'AGPL-3.0-or-later',
  transformation: 'current core/pattern/tonal/webaudio/superdough/mini/xen/edo/draw prose from the live REPL docs; editor-only, superdirt-only and print included as a bounded :StrdlLogs bridge per ADR-0074; opt-in websocket included per ADR-0076; HTML prose converted to structured plain text with entities decoded and source soft wraps joined so sentences stay intact; Strudel code examples preserved verbatim; types, tags, returns and examples bounded; seven inline visual widget entries curated from the pinned REPL widget contract (not upstream prose); runtime and Hydra facts sourced from strudel-lsp-server@1.5.0 languageDatabase documents with upstream provenance in each source field; two pinned-bundle send-surface entries documenting unavailable .midi() and .osc() at @strudel/web@1.4.0; sixteen mini-notation operator entries curated 2026-12-22 from strudel.cc/learn/mini-notation and strudel-lsp-server@1.6.0 miniNotation/documentation.js; 1.3/1.4 API facts sourced from strudel-lsp-server@1.7.0 generated languageDatabase/generated.js with upstream provenance per entry',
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
    source: 'strdl/visual.mjs + reference.json option params',
    entries: widgetOptions,
  }, null, 2) + '\n',
  'utf8');
console.log(`${green('Wrote')} ${Object.keys(widgetOptions).length} widget option sets to ${cyan(path.relative(ROOT, WIDGET_OPTIONS_TARGET))}`);
