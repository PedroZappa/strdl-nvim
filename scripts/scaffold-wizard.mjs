#!/usr/bin/env node
/**
 * Opt-in human walk for the song-structure scaffold.
 *
 * @module scripts.scaffold-wizard
 */
// Progressive, human-executed technical checks for :StrdlScaffold and
// <leader>sC. Tiers escalate from buffer edits to real arrange playback and
// edit-and-re-eval. Stylistic judgement of bundled styles lives in
// scripts/scaffold-style-wizard.mjs. Opt-in only: never called by
// tests/run.sh, make check, make verify or CI. See docs/SCAFFOLD_MANUAL.md
// for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';
import { passed_ids } from './wizard-resume.mjs';

/**
 * Paths and protocol tag for this walk.
 *
 * @typedef {object} WizardPaths
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Directory holding this walk's JSONL result logs under `tests/fixtures`.
 */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/scaffold-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/scaffold-wizard/1';

/**
 * Fixed scaffold lines used by every generated case buffer.
 *
 * Kept in sync with `lua/strdl/scaffold.lua` by a deterministic spec that
 * compares this list with the committed fixture.
 *
 * @type {ReadonlyArray<string>}
 */
export const BLANK_LINES = Object.freeze(['']);

/**
 * Minimal pre-existing source for insert-at-cursor and undo cases.
 *
 * @type {ReadonlyArray<string>}
 */
export const SOURCE_LINES = Object.freeze(['note("bd")', '// existing source']);

/**
 * Fixed scaffold lines used by cases that edit or evaluate an existing scaffold.
 *
 * @type {ReadonlyArray<string>}
 */
export const SCAFFOLD_LINES = Object.freeze([
  '// @strdl title: C major sketch',
  '// @strdl tags: scaffold, c-major, 120bpm',
  '// @strdl description: Four-section live-coding starting point.',
  'const SCALE = "c:major"',
  'const BPM = 120',
  'const BEATS = 4',
  'setcpm(BPM/BEATS)',
  '',
  '// --- motifs (mini-notation only) ---',
  'const introNotes = "<0 2 4 6>"',
  'const verseNotes = "<0 2 4 2>*2"',
  'const chorusNotes = "<4 6 7 9>"',
  'const outroNotes = "<4 2 1 0>"',
  '',
  '// --- voices (instrument + mix) ---',
  'const introVoice = "sine"',
  'const verseVoice = "triangle"',
  'const chorusVoice = "sawtooth"',
  'const outroVoice = "sine"',
  '',
  '// --- sections ---',
  'const intro = n(introNotes).scale(SCALE).sound(introVoice)',
  'const verse = n(verseNotes).scale(SCALE).sound(verseVoice)',
  'const chorus = n(chorusNotes).scale(SCALE).sound(chorusVoice).gain(0.6)',
  'const outro = n(outroNotes).scale(SCALE).sound(outroVoice).gain(0.7)',
  '',
  '// @strdl mixer: begin studio',
  'const introMix = stack(',
  '  intro.gain(slider(0.65, 0, 1, 0.05)),',
  '  intro.bus(1).busgain(slider(0.2, 0, 1, 0.05)).dry(0),',
  '  intro.bus(2).busgain(slider(0.15, 0, 1, 0.05)).dry(0)',
  ')',
  'const verseMix = stack(',
  '  verse.gain(slider(0.6, 0, 1, 0.05)),',
  '  verse.bus(1).busgain(slider(0.15, 0, 1, 0.05)).dry(0),',
  '  verse.bus(2).busgain(slider(0.25, 0, 1, 0.05)).dry(0)',
  ')',
  'const chorusMix = stack(',
  '  chorus.gain(slider(0.45, 0, 1, 0.05)),',
  '  chorus.bus(1).busgain(slider(0.25, 0, 1, 0.05)).dry(0),',
  '  chorus.bus(2).busgain(slider(0.3, 0, 1, 0.05)).dry(0)',
  ')',
  'const outroMix = stack(',
  '  outro.gain(slider(0.65, 0, 1, 0.05)),',
  '  outro.bus(1).busgain(slider(0.15, 0, 1, 0.05)).dry(0),',
  '  outro.bus(2).busgain(slider(0.2, 0, 1, 0.05)).dry(0)',
  ')',
  's("bus").n(1).delay(slider(0.5, 0.1, 1, 0.05)).delayfeedback(slider(0.4, 0, 0.8, 0.05)).room(slider(0.4, 0, 1, 0.05))',
  's("bus").n(2).room(slider(0.8, 0, 1, 0.05)).roomsize(slider(4, 1, 10, 0.5)).delay(slider(0.25, 0, 0.75, 0.05))',
  '// @strdl mixer: end',
  '',
  'arrange(',
  '  [4, introMix],',
  '  [8, verseMix],',
  '  [8, chorusMix],',
  '  [4, outroMix]',
  ')',
]);

/**
 * Parsed CLI options for the wizard.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in any result log.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} tier - Tier id filter.
 * @property {string|null} results - Explicit JSONL results path.
 */
/**
 * A verdict record appended to the JSONL log.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} [title] - Human-readable case title.
 * @property {string} [tier] - Owning tier id.
 * @property {string} [status] - Recorded verdict.
 * @property {string} [note] - Optional note or failure reason.
 */
/**
 * Shape of one tier descriptor.
 *
 * @typedef {object} ScaffoldTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/**
 * Ordered escalation tiers. STRESS runs last.
 *
 * @type {ReadonlyArray<ScaffoldTier>}
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'buffer edits', focus: 'insert, undo, refusal and keymap without runtime' },
  { id: 'T2', title: 'runtime playback', focus: 'section eval, whole-buffer arrange and hush' },
  { id: 'T3', title: 'decoupled editing', focus: 'motif/voice split, motif styles and optional layers' },
  { id: 'T4', title: 'setup modes', focus: 'retune, arrangement arcs, density and prompt flow' },
  { id: 'STRESS', title: 'stress', focus: 'hand edits and repeated re-evaluation' },
]);

/**
 * Shape of one scaffold case.
 *
 * @typedef {object} ScaffoldCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T4 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Read-only list of scaffold cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ScaffoldCase>} ScaffoldCaseList
 */
/**
 * Frozen case catalog. Complexity increases strictly so the walk escalates.
 */
export const CASES = Object.freeze([
  {
    id: 'S001-insert', tier: 'T1', step: 1, complexity: 1,
    title: 'command inserts the template at the cursor',
    lines: [...SOURCE_LINES],
    steps: [
      'Put the cursor on the existing note("bd") line, then run :StrdlScaffold',
      'Confirm the fifty-seven generated template lines appear at the cursor, not at the top',
      'Confirm the // @strdl mixer: begin studio ... end block routes the four section tracks through shared delay and hall buses',
      'Confirm the source above and below is preserved and no evaluation occurs',
    ],
    check: 'one bounded insert at the cursor, source preserved, no set started',
  },
  {
    id: 'S002-undo', tier: 'T1', step: 2, complexity: 2,
    title: 'one undo removes the entire template',
    lines: [...SOURCE_LINES],
    steps: [
      'Run :StrdlScaffold, then press u exactly once',
      'Confirm all fifty-seven inserted lines disappear and the original source returns',
      'Confirm no second undo is needed and the buffer is not otherwise changed',
    ],
    check: 'the insert is one undo block with no partial leftovers',
  },
  {
    id: 'S003-refusal', tier: 'T1', step: 3, complexity: 3,
    title: 'non-Strudel buffer is refused',
    lines: [...SOURCE_LINES],
    steps: [
      'Open a new .lua buffer with :enew and :setfiletype lua',
      'Run :StrdlScaffold and read the non-modal warning',
      'Confirm the buffer is unchanged and no scaffold is inserted',
    ],
    check: 'explicit refusal with no mutation outside a Strudel buffer',
  },
  {
    id: 'S004-keymap', tier: 'T1', step: 4, complexity: 4,
    title: 'leader sC performs the same insert',
    lines: [...SOURCE_LINES],
    steps: [
      'Return to the generated Strudel buffer and press Space then s then C (<leader> is Space here)',
      'Confirm the same fifty-seven-line template with its studio mixer is inserted at the cursor',
      'Confirm the mapping describes the scaffold in :map output and owns the key',
    ],
    check: 'the shortcut routes through the same API as the command',
  },
  {
    id: 'S010-section-eval', tier: 'T2', step: 1, complexity: 5,
    title: 'one section evaluates on its own',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Place the cursor on the const intro line and run :StrdlEval node',
      'Confirm only the intro section sounds and the arrange timeline does not start',
      'Run :StrdlHush and confirm the sound stops cleanly',
    ],
    check: 'a named section is individually evaluable without the timeline',
  },
  {
    id: 'S011-arrange', tier: 'T2', step: 2, complexity: 6,
    title: 'whole-buffer arrange plays four sections in order',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Confirm audio is granted in this session (the visual session grants it by default)',
      'Run :StrdlEval buffer and listen for intro, verse, chorus, outro in order',
      'Confirm the section lengths follow the 4/8/8/4 cycle counts, then :StrdlHush',
    ],
    check: 'one whole-buffer eval schedules the four sections in cycle order',
  },
  {
    id: 'S030-motif-voice-split', tier: 'T3', step: 1, complexity: 7,
    title: 'edit a motif and its voice independently',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffold, then change only verseNotes to "<0 4 7 9>"',
      'Change only verseVoice to "square"; confirm verseNotes and verseVoice stay separate lines',
      'Place the cursor on const verse and run :StrdlEval node, then :StrdlHush',
    ],
    check: 'editing motif or instrument needs no change to the section expression; only verse sounds',
  },
  {
    id: 'S031-motif-styles', tier: 'T3', step: 2, complexity: 8,
    title: 'wizard inserts a syncopated motif style',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW; choose custom at Starting style, then syncopated at Motif style',
      'Keep the remaining defaults, confirm the preview; confirm *Notes lines contain ~, [ and @',
      'Run :StrdlEval buffer, confirm syncopated playback, then :StrdlHush',
    ],
    check: 'syncopated mini-notation is inserted with decoupled *Notes lines and evaluates cleanly',
  },
  {
    id: 'S032-polyrhythmic-layers', tier: 'T3', step: 3, complexity: 9,
    title: 'wizard inserts polyrhythmic motifs with optional layers',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW; choose custom, polyrhythmic, custom density and drums + bass',
      'Confirm *Notes lines for drums and bass and stack(...) section bindings',
      'Run :StrdlEval buffer, confirm euclidean/polymeter motifs and layers sound, then :StrdlHush',
    ],
    check: 'advanced motifs and selected optional layers are inserted and evaluate without error',
  },
  {
    id: 'S040-retune', tier: 'T4', step: 1, complexity: 10,
    title: 'retune key and tempo without losing hand-edited motifs',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffold, then hand-edit the introNotes line',
      'Run :StrdlScaffoldRetune or <leader>sU and choose a new root, mode, BPM and beats per cycle',
      'Confirm SCALE/BPM/BEATS changed, the edited motif survived, and one undo reverts only the retune',
    ],
    check: 'retune updates key and tempo in place, preserves motifs and is one undo step',
  },
  {
    id: 'S041-arc-density', tier: 'T4', step: 2, complexity: 11,
    title: 'custom density and build arc give per-section layer masks',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW, choose custom then band density and build arc',
      'Confirm intro is lead-only, verse stacks bass, chorus stacks all layers, outro stacks synth',
      'Run :StrdlEval buffer, listen for the build, then :StrdlHush',
    ],
    check: 'per-section stack masks follow the build arc and evaluate without error',
  },
  {
    id: 'S042-style-bundle', tier: 'T4', step: 3, complexity: 12,
    title: 'bundled house style uses the short five-prompt flow',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW and choose house; then root d, mode minor, BPM 124',
      'Confirm only five prompts appear and the buffer carries house drum/bass patterns and syncopated motifs',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'house bundle sets motifs, layers and tempo with a short prompt flow',
  },
  {
    id: 'S043-sketch-density', tier: 'T4', step: 4, complexity: 13,
    title: 'sketch density renders one lead instrument per section',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW, choose custom then sketch density',
      'Confirm no layer *Notes declarations and no section stack(...) appear outside the studio mixer block',
      'Run :StrdlEval buffer, confirm the four lead sections play, then :StrdlHush',
    ],
    check: 'sketch density emits a clean single-instrument scaffold',
  },
  {
    id: 'S044-ensemble-counter', tier: 'T4', step: 5, complexity: 14,
    title: 'ensemble density adds a slower counter-melody layer',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW, choose custom then ensemble density',
      'Confirm counterNotes, counterVoice and counter appear and sections stack drums, bass, synth, counter',
      'Run :StrdlEval buffer, listen for the counter-melody under the lead, then :StrdlHush',
    ],
    check: 'ensemble density renders and plays a five-voice stack without error',
  },
  {
    id: 'S045-harmony-retune', tier: 'T4', step: 6, complexity: 15,
    title: 'harmony chords follow key changes and respect hand edits',
    lines: [...BLANK_LINES],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW; choose custom, then chords at the harmony prompt',
      'Run :StrdlScaffoldRetune or <leader>sU to a new key; confirm chordsNotes follows automatically',
      'Hand-edit chordsNotes, retune again and choose Keep, then confirm the hand edit survives',
    ],
    check: 'key-derived chords retune automatically; hand-edited chords are kept unless updated',
  },
  {
    id: 'S020-edit-reeval', tier: 'STRESS', step: 1, complexity: 17,
    title: 'hand edits and repeated re-evaluation stay stable',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Change [4, introMix] to [2, introMix] and the introNotes value to "<5 7 9 11>"',
      'Run :StrdlEval buffer twice in quick succession and listen for the edited section',
      'Run :StrdlHush, then :StrdlScaffold again in a fresh buffer to confirm no state leaks',
    ],
    check: 'edited source takes effect and repeated evaluation leaves no stale set',
  },
]);

/**
 * Render one case into a self-contained `.strudel` fixture buffer.
 *
 * Includes the Strudel lines, provenance metadata, tier and complexity, the
 * numbered manual steps, the expected check and a repeatable `--only` command.
 * Pure: returns text without writing files.
 *
 * @param {ScaffoldCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {ScaffoldTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Scaffold ${testCase.id}`,
    '// @strdl tags: test, scaffold, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SCAFFOLD_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlScaffold       insert the template again in a fresh buffer',
    '//   <leader>sC           same insert through the mapping',
    '//   :StrdlScaffoldWizard configure key, motif style, tempo and layers',
    '//   <leader>sW           same setup through the mapping',
    '//   :StrdlScaffoldRetune retune key and tempo in place',
    '//   <leader>sU           same retune through the mapping',
    '//   :StrdlEval node      evaluate the section under the cursor',
    '//   :StrdlEval buffer    evaluate the whole arrange timeline',
    '//   :StrdlHush           stop the current set',
    '//   :checkhealth strdl  inspect runtime, consent and helper state',
    '//   :q                   return to the wizard and record a verdict',
    `//   shell: node scripts/scaffold-wizard.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',
  ].join('\n');
}

/**
 * Print one case's tier, title, steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because an
 * alternate screen can erase the first print.
 *
 * @param {ScaffoldCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {ScaffoldTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into wizard options.
 *
 * Value-taking flags consume the next argv element; unknown flags and missing
 * values throw.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown option or a missing value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    switch (argv[index]) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[++index]; break;
      case '--tier': options.tier = argv[++index]; break;
      case '--results': options.results = argv[++index]; break;
      default: throw new Error(`unknown option: ${argv[index]}`);
    }
  }
  if (options.only === undefined || options.tier === undefined || options.results === undefined) {
    throw new Error('--only, --tier and --results each require a value');
  }
  return options;
}

/**
 * Build the CLI help text.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/scaffold-wizard.mjs [options]',
    '',
    'Progressive, human-executed scaffold checks. T1 covers buffer edits, T2',
    'covers real arrange playback, and STRESS covers edits and re-evaluation.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'The controlled session grants audio consent by default, so playback cases',
    'need no extra command. Insert and undo cases do not start a set.',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/SCAFFOLD_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * Spawns `sh scripts/visual-session.sh` with the case file and case id in the
 * environment. Audio consent is granted by the session for playback cases.
 *
 * @param {ScaffoldCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
  };
  const result = spawnSync('sh', [script], { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * @returns {string[]} Absolute paths of result logs, sorted ascending.
 */
export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one timestamped result record to a JSONL log.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id` and `status`.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select the cases the wizard should walk.
 *
 * --only filters by substring, --tier filters by tier, and --resume removes
 * ids already passed in the latest log. Only one filter branch applies.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {ScaffoldCaseList} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
  } else if (options.tier) {
    const tier = options.tier;
    cases = cases.filter((testCase) => testCase.tier === tier);
    if (cases.length === 0) throw new Error(`no case matches --tier ${tier}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  return cases;
}

/**
 * Print pass/fail/skip/note totals, failures and the results path.
 *
 * @param {Record<string, number>} totals - Response counts.
 * @param {string[]} failures - Case ids that failed, in walk order.
 * @param {string} resultsFile - Path where the results were saved.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive scaffold walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the latest
 * log for passed ids, writes each case buffer into a fresh temp directory,
 * launches Neovim unless --no-launch, and prompts for verdicts. Every response
 * is appended to the JSONL log. Quitting early keeps the results already saved.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or no case matches a filter.
 * @private
 */
async function wizard(options) {
  if (!process.stdin.isTTY) {
    throw new Error('--run needs an interactive terminal; use --list or --help instead');
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const resultsFile = options.results || join(RESULTS_DIR, `${stamp}.jsonl`);
  mkdirSync(dirname(resultsFile), { recursive: true });

  const passed = options.resume
    ? passed_ids(options.results ? [options.results] : result_files())
    : new Set();

  const cases = select_cases(options, passed);
  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-scaffold-wizard-'));

  process.stdout.write(`${blue('Scaffold walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from buffer edits to playback and stress. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SCAFFOLD_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch or reprint the current case after a verdict.
       *
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or repeats the details.
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the scaffold\n`);
        // An alternate screen can erase the pre-launch print.
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunch_case();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write(dim('Stopping early; results so far are saved.\n'));
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question(magenta('  note: '));
          append_result(resultsFile, { case_id: testCase.id, status: 'note', note });
          totals.note += 1;
          continue;
        }
        if (Object.hasOwn(responses, answer)) {
          status = responses[answer];
          continue;
        }
        process.stdout.write(verdict_keys());
      }

      const note = status === 'pass' ? '' : (await prompt.question(dim('  reason (optional): '))).trim();
      append_result(resultsFile, {
        case_id: testCase.id, title: testCase.title, tier: testCase.tier, status,
        ...(note ? { note } : {}),
      });
      totals[status] += 1;
      if (status === 'fail') failures.push(testCase.id);
    }
  } finally {
    prompt.close();
    rmSync(work_dir, { recursive: true, force: true });
  }
  return summarize(totals, failures, resultsFile);
}

/**
 * CLI entry point.
 *
 * Prints help for --help or with no action flag, a tiered case list for
 * --list, and otherwise awaits the interactive wizard so callers can catch
 * rejected promises.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {Promise<void>}
 */
export async function main(argv) {
  const options = parse_args(argv);
  if (options.help || (!options.list && !options.run)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const tier of TIERS) {
      process.stdout.write(`\n${blue(tier.id)} — ${bold(tier.title)} ${dim(`(${tier.focus})`)}\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${cyan(testCase.id)}  ${testCase.title}\n`);
      }
    }
    return;
  }
  await wizard(options);
}

/**
 * True when this module is executed directly as `node scripts/scaffold-wizard.mjs`.
 *
 * Guards the side-effecting main() call so tests can import exported helpers.
 */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
