#!/usr/bin/env node
/**
 * Interactive selector for strdl.nvim's opt-in wizards and real-engine checks.
 *
 * One Make rule per catalog replaces dozens of near-identical wrapper rules.
 * The catalogs are the single source of truth for entry ids, descriptions,
 * environment flags and commands; Make aliases keep documented target names
 * working by delegating to `--select <id>`. Both menus are strictly opt-in and
 * never called by tests/run.sh, make check, make verify, or CI.
 *
 * Usage: node scripts/menu.mjs --menu <wizards|real-checks> [options]
 *
 * @module scripts.menu
 * @see docs/DEVELOPMENT.md
 */

import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createInterface } from 'node:readline/promises';
import { bold, cyan, dim } from './wizard-colors.mjs';

/** Absolute repository root, used as the working directory for launches. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');

/**
 * One selectable command in a menu catalog.
 *
 * @typedef {object} MenuEntry
 * @property {string} id - Stable Make target name and selector.
 * @property {string} title - Short human-readable label.
 * @property {string} group - Display group shown by --list and the menu.
 * @property {string} description - One-line description of what the check does.
 * @property {string} command - Executable name; `nvim` honours the NVIM env var.
 * @property {string[]} args - Arguments passed to the executable.
 * @property {Record<string,string>} env - Environment overrides for the launch.
 */

/**
 * Read-only list of catalog entries, as produced by Object.freeze.
 *
 * @typedef {ReadonlyArray<MenuEntry>} MenuEntryList
 */

/**
 * Resolved command ready to spawn.
 *
 * @typedef {object} Invocation
 * @property {string} command - Executable to spawn.
 * @property {string[]} args - Full argument list including forwarded extras.
 * @property {Record<string,string|undefined>} env - Inherited environment plus
 *   the entry's opt-in flags.
 */

/**
 * Parsed command-line options.
 *
 * @typedef {object} MenuOptions
 * @property {string|null} menu - Catalog name from `--menu`.
 * @property {boolean} list - Print the catalog instead of launching.
 * @property {boolean} help - Print help and exit.
 * @property {string|null} select - Entry id to launch without prompting.
 * @property {string[]} extra - Extra arguments forwarded to the launched script.
 */

/**
 * Create one frozen catalog entry with explicit launch metadata.
 *
 * @param {string} id - Stable Make target name and selector.
 * @param {string} title - Short human-readable label.
 * @param {string} group - Display group shown by --list and the menu.
 * @param {string} description - One-line description of what the check does.
 * @param {string} command - Executable name; `nvim` honours the NVIM env var.
 * @param {string[]} args - Arguments passed to the executable.
 * @param {Record<string,string>} [env={}] - Environment overrides for launch.
 * @returns {MenuEntry} Frozen catalog entry.
 */
function makeEntry(id, title, group, description, command, args, env = {}) {
  return Object.freeze({ id, title, group, description, command, args, env });
}

/**
 * Frozen catalog of opt-in interactive human wizards.
 *
 * Every entry runs one `scripts/*.mjs --run` wizard and records operator
 * verdicts in a local JSONL log.
 *
 * @type {MenuEntryList}
 */
export const WIZARDS = Object.freeze([
  makeEntry('visual-matrix', 'Visual widget matrix', 'core',
    'Combination matrix of 1-5 inline graphics calls',
    'node', ['scripts/visual-matrix.mjs', '--run']),
  makeEntry('sidebar-manual', 'Sidebar UX checklist', 'core',
    'Opt-in sidebar UX checklist walk',
    'node', ['scripts/sidebar-manual.mjs', '--run']),
  makeEntry('external-io-manual', 'External I/O checks', 'core',
    'WAV export, fake-peer gates, audio consent, OSC and WebMIDI',
    'node', ['scripts/external-io-manual.mjs', '--run']),
  makeEntry('hydra-visual-manual', 'Hydra inline frames', 'core',
    'Real Hydra capture and inline frame lifecycle',
    'node', ['scripts/hydra-visual-manual.mjs', '--run']),
  makeEntry('mcp-manual', 'strudel-mcp client', 'core',
    'Real strudel-mcp binary handshake, lookup and stress',
    'node', ['scripts/mcp-manual.mjs', '--run']),
  makeEntry('mcp-context-manual', 'MCP live editor context', 'core',
    'Neovim writer to strudel-mcp session resource walk',
    'node', ['scripts/mcp-context-manual.mjs', '--run']),
  makeEntry('mcp-runtime-manual', 'MCP muted runtime', 'core',
    'Opt-in grant, muted evaluation and revocation walk',
    'node', ['scripts/mcp-runtime-manual.mjs', '--run']),
  makeEntry('label-eval-manual', 'Labelled-pattern evaluation', 'core',
    'Single, labelled and lifecycle pattern evaluation',
    'node', ['scripts/label-eval-manual.mjs', '--run']),
  makeEntry('full-window-wizard', 'Full-window visual walk', 'core',
    'Underscoreless draw methods, Hydra background and lifecycle',
    'node', ['scripts/full-window-wizard.mjs', '--run']),
  makeEntry('slider-wizard', 'Live slider control walk', 'core',
    'Extmark sliders, bounds, composition and lifecycle',
    'node', ['scripts/slider-wizard.mjs', '--run']),
  makeEntry('browser-policy-wizard', 'Browser launch policy walk', 'core',
    'CDP flags, loopback URL, inert cdp_port and real launch',
    'node', ['scripts/browser-policy-wizard.mjs', '--run']),
  makeEntry('completion-wizard', 'Built-in completion walk', 'core',
    'Identifier prefixes, exclusions, lifecycle and stress',
    'node', ['scripts/completion-wizard.mjs', '--run']),
  makeEntry('completion-doc-wizard', 'Duplicate completion docs', 'core',
    'Window inventory and isolation for doubled () and {} documentation',
    'node', ['scripts/completion-doc-wizard.mjs', '--run']),
  makeEntry('extmarks-wizard', 'Current-note extmarks', 'core',
    'Source extmarks over mini notation and variables',
    'node', ['scripts/extmarks-wizard.mjs', '--run']),
  makeEntry('multi-call-wizard', 'Multi-call-per-line visuals', 'core',
    'Several graphics calls sharing one source line',
    'node', ['scripts/multi-call-wizard.mjs', '--run']),
  makeEntry('chord-audio-parity', 'Chord sound and extmarks', 'core',
    'Chord-symbol sound and extmark parity walk',
    'node', ['scripts/chord-audio-parity.mjs', '--run']),
  makeEntry('scaffold-wizard', 'Song-structure scaffold', 'core',
    'Technical human walk of the real-engine scaffold',
    'node', ['scripts/scaffold-wizard.mjs', '--run']),
  makeEntry('scaffold-style-wizard', 'Scaffold style assessment', 'core',
    'Stylistic human assessment of generated scaffold styles',
    'node', ['scripts/scaffold-style-wizard.mjs', '--run']),
  makeEntry('scaffold-setup-wizard', 'Scaffold setup wizard walk', 'core',
    'Prompt flow, repeatable presets, named sections, edges and stress',
    'node', ['scripts/scaffold-setup-wizard.mjs', '--run']),
  makeEntry('samples-wizard', 'Audio sample audit', 'core',
    'Independent listening check of drum samples, synths and soundfonts',
    'node', ['scripts/samples-wizard.mjs', '--run']),
  makeEntry('effects-wizard', 'Effect chains walk', 'core',
    'Human walk of :StrdlEffect, fuzzy picker and live slider bars',
    'node', ['scripts/effects-wizard.mjs', '--run']),
  makeEntry('mixer-wizard', 'Global mixer walk', 'core',
    'Human walk of :StrdlMixer, bus sends and project presets',
    'node', ['scripts/mixer-wizard.mjs', '--run']),
  makeEntry('mixer-variant-wizard', 'Mixer sliders toggle walk', 'core',
    'Human walk of :StrdlMixer <preset> toggle, value carry and stress',
    'node', ['scripts/mixer-variant-wizard.mjs', '--run']),
  makeEntry('mixer-perf-wizard', 'Mixer performance walk', 'core',
    'Audible lag, voice culling and slider-stall checks',
    'node', ['scripts/mixer-perf-wizard.mjs', '--run']),
  makeEntry('source-highlight-wizard', 'Source-highlight stability', 'core',
    'Human walk of source-highlight stability',
    'node', ['scripts/source-highlight-wizard.mjs', '--run']),
  makeEntry('pianoroll-parity', '_pianoroll parity', 'parity',
    'Progressive piano-roll parity walk',
    'node', ['scripts/pianoroll-parity.mjs', '--run']),
  makeEntry('pitchwheel-parity', '_pitchwheel parity', 'parity',
    'Progressive pitchwheel parity walk',
    'node', ['scripts/pitchwheel-parity.mjs', '--run']),
  makeEntry('punchcard-parity', '_punchcard parity', 'parity',
    'Progressive punchcard parity walk',
    'node', ['scripts/punchcard-parity.mjs', '--run']),
  makeEntry('scope-parity', '_scope parity', 'parity',
    'Progressive inline scope parity walk',
    'node', ['scripts/scope-parity.mjs', '--run']),
  makeEntry('spectrum-parity', '_spectrum parity', 'parity',
    'Progressive inline spectrum parity walk',
    'node', ['scripts/spectrum-parity.mjs', '--run']),
  makeEntry('spectrum-waterfall-wizard', 'Spectrum waterfall walk', 'parity',
    'Progressive inline _spectrum waterfall parity walk',
    'node', ['scripts/spectrum-waterfall-wizard.mjs', '--run']),
  makeEntry('spiral-parity', '_spiral parity', 'parity',
    'Progressive inline spiral parity walk',
    'node', ['scripts/spiral-parity.mjs', '--run']),
  makeEntry('genre-presets-wizard', 'Genre preset instruments', 'core',
    'Human listening, GM fetch, masking and headroom walk',
    'node', ['scripts/genre-presets-wizard.mjs', '--run']),
  makeEntry('voices-wizard', 'Voice handle picker', 'core',
    'Category queries, insert, swap, Sounds folders and audible handles',
    'node', ['scripts/voices-wizard.mjs', '--run']),
]);

/**
 * Frozen catalog of opt-in real-engine and matrix checks.
 *
 * Every entry sets its `STRDL_*` opt-in flag before running a local integration
 * script; none of them is part of check, verify or CI.
 *
 * @type {MenuEntryList}
 */
export const REAL_CHECKS = Object.freeze([
  makeEntry('real-engine-smoke', 'Hidden-engine smoke', 'engine',
    'connect, evaluate, draw-capture and quit',
    'sh', ['tests/integration/real_headless_engine.sh'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-engine-perf', 'Frame and eval performance', 'engine',
    'Opt-in frame, eval and metrics verification',
    'node', ['tests/integration/real_engine_perf.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-engine-controls', 'Eval, stop and panic', 'engine',
    'Opt-in real engine control verification',
    'node', ['tests/integration/real_engine_controls.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-engine-hydra', 'Hydra capture', 'engine',
    'Opt-in real Hydra capture verification',
    'node', ['tests/integration/real_engine_hydra.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-engine-inline', 'Inline visual verification', 'engine',
    'Opt-in real inline visual verification',
    'node', ['tests/integration/real_inline.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-full-window', 'Full-window draw methods', 'engine',
    'Underscoreless canvas methods as bounded background frames',
    'node', ['tests/integration/real_full_window.mjs'],
    { STRDL_REAL_FULL_WINDOW: '1' }),
  makeEntry('real-sample-network', 'Network sample-map gate', 'engine',
    'Startup notice and offline sample_maps=0 flag',
    'node', ['tests/integration/real_sample_network.mjs'],
    { STRDL_REAL_SAMPLE_NETWORK: '1' }),
  makeEntry('real-scaffold', 'Scaffold evaluation', 'engine',
    'Real-engine evaluation of the committed scaffold fixture',
    'node', ['tests/integration/real_scaffold.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-effects', 'Effect-chain evaluation', 'engine',
    'Real-engine evaluation of every static and slider effect chain',
    'node', ['tests/integration/real_effects.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-mixer', 'Mixer bus-model evaluation', 'engine',
    'Real-engine evaluation of bus send shapes and generated presets',
    'node', ['tests/integration/real_mixer.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('visual-engine-baseline', 'Real-frame and image baseline', 'engine',
    'Advisory real-frame and Neovim image baseline; never gates',
    'node', ['tests/integration/visual_engine_baseline.mjs'],
    { STRDL_REAL_ENGINE: '1' }),
  makeEntry('real-native-img', 'Neovim 0.13 vim.ui.img contract', 'engine',
    'Opt-in native image contract check',
    'sh', ['tests/integration/real_native_img.sh'],
    { STRDL_REAL_NATIVE_IMG: '1' }),
  makeEntry('real-audio-consent', 'Audio consent and audible set', 'io',
    'Operator confirms sound; never gated',
    'node', ['tests/integration/real_audio_consent.mjs'],
    { STRDL_REAL_AUDIO: '1' }),
  makeEntry('real-export-wav', 'Local WAV export', 'io',
    'Opt-in real local WAV export check',
    'node', ['tests/integration/real_export_wav.mjs'],
    { STRDL_REAL_EXPORT_WAV: '1' }),
  makeEntry('io-fake-peers', 'Fake-peer OSC/MIDI/export gate', 'io',
    'Opt-in fake-peer gate smoke in headless Neovim',
    'nvim', ['--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE',
      '-l', 'tests/integration/io_fake_peers.lua'],
    { STRDL_IO_PEERS: '1' }),
  makeEntry('real-pianoroll-matrix', '_pianoroll settings matrix', 'visual matrix',
    'Systematic _pianoroll settings render check',
    'node', ['tests/integration/real_pianoroll_matrix.mjs'],
    { STRDL_REAL_PIANOROLL: '1' }),
  makeEntry('real-punchcard-matrix', '_punchcard settings matrix', 'visual matrix',
    'Systematic _punchcard settings render check',
    'node', ['tests/integration/real_punchcard_matrix.mjs'],
    { STRDL_REAL_PUNCHCARD: '1' }),
  makeEntry('real-scope-matrix', '_scope settings matrix', 'visual matrix',
    'Systematic _scope settings render check',
    'node', ['tests/integration/real_scope_matrix.mjs'],
    { STRDL_REAL_SCOPE: '1' }),
  makeEntry('real-scope-waveform', 'Two-scope live waveform', 'visual matrix',
    'Live waveform check with session audio consent',
    'node', ['tests/integration/real_scope_waveform.mjs'],
    { STRDL_REAL_SCOPE_WAVEFORM: '1' }),
  makeEntry('real-spectrum-matrix', '_spectrum settings matrix', 'visual matrix',
    'Systematic _spectrum settings render check',
    'node', ['tests/integration/real_spectrum_matrix.mjs'],
    { STRDL_REAL_SPECTRUM: '1' }),
  makeEntry('real-spectrum-bars', 'Two-spectrum live bars', 'visual matrix',
    'Live spectrum bar check with session audio consent',
    'node', ['tests/integration/real_spectrum_bars.mjs'],
    { STRDL_REAL_SPECTRUM_BARS: '1' }),
  makeEntry('real-spectrum-waterfall', 'Spectrum waterfall options', 'visual matrix',
    'Live speed and dB-window waterfall check',
    'node', ['tests/integration/real_spectrum_waterfall.mjs'],
    { STRDL_REAL_SPECTRUM_WATERFALL: '1' }),
  makeEntry('real-print-bridge', 'Print log bridge', 'visual matrix',
    'Live print() / _print() to :StrdlLogs check',
    'node', ['tests/integration/real_print_bridge.mjs'],
    { STRDL_REAL_PRINT_BRIDGE: '1' }),
  makeEntry('real-websocket-bridge', 'WebSocket signal bridge', 'visual matrix',
    'Live opt-in websocket() parity and cleanup check',
    'node', ['tests/integration/real_websocket_bridge.mjs'],
    { STRDL_REAL_WEBSOCKET: '1' }),
  makeEntry('real-composite-perf', 'Composite paint benchmark', 'visual matrix',
    'Advisory three-painter full-window composite benchmark',
    'node', ['tests/integration/real_composite_perf.mjs'],
    { STRDL_REAL_COMPOSITE_PERF: '1' }),
  makeEntry('real-spiral-matrix', '_spiral settings matrix', 'visual matrix',
    'Systematic _spiral settings render check',
    'node', ['tests/integration/real_spiral_matrix.mjs'],
    { STRDL_REAL_SPIRAL: '1' }),
  makeEntry('real-pitchwheel-matrix', '_pitchwheel settings matrix', 'visual matrix',
    'Systematic _pitchwheel settings render check',
    'node', ['tests/integration/real_pitchwheel_matrix.mjs'],
    { STRDL_REAL_PITCHWHEEL: '1' }),
  makeEntry('real-animate-lifecycle', 'Animated frame lifecycle', 'visual matrix',
    'Opt-in animated frame change and cleanup check',
    'node', ['tests/integration/real_animate_lifecycle.mjs'],
    { STRDL_REAL_ANIMATE: '1' }),
  makeEntry('real-gm-fonts', 'GM font HTTP and zone probe', 'engine',
    'Opt-in WebAudioFont bank availability and MIDI coverage probe',
    'node', ['tests/integration/real_gm_fonts.mjs'],
    { STRDL_REAL_GM_FONTS: '1' }),
  makeEntry('real-genre-presets', 'Instrument preset evaluation', 'engine',
    'Opt-in real-engine evaluation of all 23 generated instrument presets',
    'node', ['tests/integration/real_genre_presets.mjs'],
    { STRDL_REAL_GENRE_PRESETS: '1' }),
  makeEntry('real-genre-audio', 'Dense GM level measurement', 'engine',
    'Opt-in peak, RMS, approximate LUFS and clipping measurement',
    'node', ['tests/integration/real_genre_audio.mjs'],
    { STRDL_REAL_GENRE_AUDIO: '1' }),
]);

/**
 * Catalogs keyed by `--menu` name.
 *
 * @type {Record<string, ReadonlyArray<MenuEntry>>}
 */
export const MENUS = Object.freeze({
  wizards: WIZARDS,
  'real-checks': REAL_CHECKS,
});

/** Help text printed by `--help`. */
export const HELP = [
  'Usage: node scripts/menu.mjs --menu <wizards|real-checks> [options] [-- extra...]',
  '',
  'Choose an opt-in check from a catalog, or launch one directly. Never called',
  'by tests/run.sh, make check, make verify, or CI.',
  '',
  '  --menu <name>       catalog: wizards or real-checks (required)',
  '  --list              list numbered entries grouped by category',
  '  --select <id>       launch one entry without prompting',
  '  -- extra...         extra arguments forwarded to the selected script',
  '  -h, --help          show this help',
  '',
  'With no --list or --select, an interactive numbered picker is shown.',
].join('\n');

/**
 * Render the numbered catalog for `--list` or the interactive picker.
 *
 * @param {string} name - Catalog name shown in the heading.
 * @param {MenuEntryList} entries - Ordered entries to display.
 * @returns {string} Deterministic plain or coloured menu text.
 */
export function render_menu(name, entries) {
  const lines = [bold(`strdl.nvim — ${name}`), ''];
  /** @type {string|null} */
  let group = null;
  entries.forEach((entry, index) => {
    if (entry.group !== group) {
      group = entry.group;
      if (lines[lines.length - 1] !== '') lines.push('');
      lines.push(dim(`== ${group} ==`), '');
    }
    lines.push(`  ${String(index + 1).padStart(2)}) ${cyan(entry.id.padEnd(26))} ${entry.title}`);
  });
  lines.push('', dim('Enter a number or id; q quits.'));
  return lines.join('\n');
}

/**
 * Resolve a picker answer to one catalog entry.
 *
 * Accepts a 1-based index, an exact id, or a unique case-insensitive id
 * substring. Ambiguous, out-of-range and unknown answers resolve to null.
 *
 * @param {MenuEntryList} entries - Catalog to search.
 * @param {string} choice - Number or id typed by the operator.
 * @returns {MenuEntry|null} Matching entry, or null when unresolved.
 */
export function resolve_entry(entries, choice) {
  const query = String(choice ?? '').trim();
  if (query === '') return null;
  if (/^\d+$/.test(query)) {
    return entries[Number(query) - 1] ?? null;
  }
  const exact = entries.find((entry) => entry.id === query);
  if (exact) return exact;
  const lower = query.toLowerCase();
  const matches = entries.filter((entry) => entry.id.toLowerCase().includes(lower));
  return matches.length === 1 ? matches[0] : null;
}

/**
 * Compose the command, args and environment used to launch one entry.
 *
 * The `nvim` command honours `NVIM` so `make NVIM=...` reaches the entry.
 * Extra arguments are appended after the entry's own arguments.
 *
 * @param {MenuEntry} entry - Catalog entry to launch.
 * @param {string[]} [extra=[]] - Additional arguments forwarded verbatim.
 * @returns {Invocation} Ready-to-spawn invocation.
 */
export function build_invocation(entry, extra = []) {
  const command = entry.command === 'nvim' ? (process.env.NVIM || 'nvim') : entry.command;
  return {
    command,
    args: [...entry.args, ...extra],
    env: { ...process.env, ...entry.env },
  };
}

/**
 * Parse menu CLI options; arguments after `--` are forwarded to the target.
 *
 * @param {string[]} argv - Arguments excluding the Node executable and script.
 * @returns {MenuOptions} Parsed options.
 * @throws {Error} If an unknown option is supplied.
 */
export function parse_args(argv) {
  /** @type {MenuOptions} */
  const options = { menu: null, list: false, help: false, select: null, extra: [] };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--') {
      options.extra = argv.slice(i + 1);
      break;
    }
    switch (arg) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--menu': options.menu = argv[i + 1] ?? null; i += 1; break;
      case '--select': options.select = argv[i + 1] ?? null; i += 1; break;
      default: throw new Error(`unknown option: ${arg}`);
    }
  }
  return options;
}

/**
 * Prompt until the operator picks an entry or quits.
 *
 * Prints the numbered menu first. Requires a TTY so piped input never
 * silently starts an interactive session; `io` allows deterministic tests to
 * supply a fake prompt without a terminal.
 *
 * @param {string} name - Catalog name shown in the menu heading.
 * @param {MenuEntryList} entries - Catalog to display and search.
 * @param {object} [io={}] - Optional stdio overrides for tests.
 * @param {boolean} [io.isTTY] - Whether input is a terminal.
 * @param {function(string): Promise<string>} [io.question] - Prompt implementation.
 * @param {function(string): void} [io.print] - Output printer.
 * @returns {Promise<MenuEntry|null>} Chosen entry, or null on quit or EOF.
 * @throws {Error} If stdin is not a terminal.
 */
export async function interactive_select(name, entries, io = {}) {
  if ((io.isTTY ?? Boolean(process.stdin.isTTY)) === false) {
    throw new Error('interactive selection needs a terminal; use --list or --select <id>');
  }
  const print = io.print ?? ((text) => console.log(text));
  print(render_menu(name, entries));
  let ask = io.question;
  /** @type {import('node:readline/promises').Interface|null} */
  let rl = null;
  if (!ask) {
    rl = createInterface({ input: process.stdin, output: process.stdout });
    ask = (query) => (rl ? rl.question(query) : Promise.resolve(''));
  }
  try {
    for (;;) {
      const answer = (await ask('Select [number or id, q to quit]: ')).trim();
      if (answer === '') continue;
      if (answer.toLowerCase() === 'q' || answer.toLowerCase() === 'quit') return null;
      const entry = resolve_entry(entries, answer);
      if (entry) return entry;
      print(`Unknown or ambiguous selection: ${answer}`);
    }
  } finally {
    if (rl) rl.close();
  }
}

/**
 * Launch one catalog entry and return its exit status.
 *
 * @param {MenuEntry} entry - Catalog entry to launch.
 * @param {string[]} extra - Extra arguments forwarded to the entry.
 * @returns {number} Child exit status, or 1 on spawn failure.
 */
function launch(entry, extra) {
  const invocation = build_invocation(entry, extra);
  console.log(`[menu] ${entry.id}: ${invocation.command} ${invocation.args.join(' ')}`);
  const result = spawnSync(invocation.command, invocation.args, {
    cwd: REPO_ROOT,
    env: invocation.env,
    stdio: 'inherit',
  });
  if (result.error) {
    console.error(`[menu] could not launch ${entry.id}: ${result.error.message}`);
    return 1;
  }
  return result.status ?? 1;
}

/**
 * Run the menu CLI and return the process exit code.
 *
 * @param {string[]} argv - Arguments excluding the Node executable and script.
 * @returns {Promise<number>} Exit code: 0 on help/list/quit, child status on launch.
 */
export async function main(argv) {
  try {
    const options = parse_args(argv);
    if (options.help || argv.length === 0) {
      console.log(HELP);
      return 0;
    }
    if (!options.menu || !Object.hasOwn(MENUS, options.menu)) {
      console.error(`[menu] unknown --menu; expected one of: ${Object.keys(MENUS).join(', ')}`);
      return 1;
    }
    const entries = MENUS[options.menu];
    if (options.list) {
      console.log(render_menu(options.menu, entries));
      return 0;
    }
    /** @type {MenuEntry|null} */
    let entry;
    if (options.select !== null) {
      entry = resolve_entry(entries, options.select);
      if (!entry) {
        console.error(`[menu] unknown entry: ${options.select} (use --list to see ids)`);
        return 1;
      }
    } else {
      entry = await interactive_select(options.menu, entries);
      if (!entry) return 0;
    }
    return launch(entry, options.extra);
  } catch (error) {
    console.error(`[menu] ${error instanceof Error ? error.message : String(error)}`);
    return 1;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = await main(process.argv.slice(2));
}
