#!/usr/bin/env node
/**
 * Manual visual widget matrix generator and response wizard.
 *
 * Builds `.strudel` cases for every combination of one to five inline graphics
 * calls (or every ordered permutation with --ordered), writes them with a
 * manifest, then optionally launches Neovim and records pass/fail/skip/note
 * responses in a local JSONL log. Opt-in only: never called by tests/run.sh,
 * make check, make verify, or CI.
 *
 * @module scripts/visual-matrix
 * @see docs/VISUAL_MATRIX.md
 */
// Manual visual widget matrix: generate .strudel cases for every combination
// of 1-5 inline graphics calls and collect pass/fail/skip responses in a
// terminal wizard. This is opt-in and never called by tests/run.sh, make
// check/verify, or CI. See docs/VISUAL_MATRIX.md for the procedure.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/**
 * Root paths, protocol tag and matrix size bounds.
 *
 * REPO_ROOT is the repository root, FIXTURE_ROOT holds generated cases,
 * RESULTS_DIR holds JSONL logs, MATRIX_VERSION gates manifest compatibility,
 * and MIN_SIZE/MAX_SIZE bound combination size.
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Fixture root holding generated case directories and the results directory.
 */
export const FIXTURE_ROOT = join(REPO_ROOT, 'tests/fixtures/visual-matrix');
/**
 * Directory holding the matrix wizard's JSONL result logs.
 */
export const RESULTS_DIR = join(FIXTURE_ROOT, 'results');
/**
 * Protocol version for manifests and appended result records.
 *
 * loadCases() rejects a manifest carrying any other version rather than
 * assuming compatibility.
 */
export const MATRIX_VERSION = 'strdl/visual-matrix/1';
/**
 * Smallest number of graphics calls in a generated combination case.
 */
export const MIN_SIZE = 1;
/**
 * Largest number of graphics calls in a generated combination case.
 */
export const MAX_SIZE = 5;

/**
 * One user-triggerable inline visual in WIDGETS.
 *
 * @typedef {object} Widget
 * @property {string} id - Short widget identifier used in case ids.
 * @property {string} method - Strudel graphics method name.
 * @property {string} pattern - Ready-to-use Strudel expression for the widget.
 * @property {string} data - What the painter captures, for documentation.
 */
/**
 * Read-only list of widgets, as produced by Object.freeze on WIDGETS.
 *
 * @typedef {ReadonlyArray<Widget>} WidgetList
 */
// The six v1.0.0 matrix visuals. `_animate` stays implemented and detected by
// the hidden page's GRAPHIC_METHODS, but is deferred from this walk while
// upstream Pattern.animate is still under development.
/**
 * Frozen catalog of the six inline visuals the v1.0.0 matrix combines.
 *
 * Must stay in sync with the hidden page's `GRAPHIC_METHODS` (see
 * docs/PLUGIN_SKELETON.md section 4), apart from the deliberately deferred
 * `_animate`. Each entry supplies both an id and a ready-to-use Strudel pattern.
 */
export const WIDGETS = Object.freeze([
  {
    id: 'pianoroll',
    method: '_pianoroll',
    pattern: 'note("<c4 e4 g4 b4>*2").gain(0.02)._pianoroll()',
    data: 'pattern haps (call-site painter)',
  },
  {
    id: 'punchcard',
    method: '_punchcard',
    pattern: 's("bd sd hh*2 cp").gain(0.02)._punchcard()',
    data: 'pattern haps (transformation-aware painter)',
  },
  {
    id: 'spiral',
    method: '_spiral',
    pattern: 'note("<c4 e4 g4>*2").gain(0.02)._spiral()',
    data: 'pattern haps (spiral painters)',
  },
  {
    id: 'pitchwheel',
    method: '_pitchwheel',
    pattern: 'note("<c4 e4 g4>*2").gain(0.02)._pitchwheel()',
    data: 'pattern haps (freq/note)',
  },
  {
    id: 'scope',
    method: '_scope',
    pattern: 'note("<c4 e4 g4>*2").s("sawtooth").gain(0.02)._scope()',
    data: 'analyser time samples',
  },
  {
    id: 'spectrum',
    method: '_spectrum',
    pattern: 'note("<c4 e4 g4>*2").s("sawtooth").gain(0.02)._spectrum()',
    data: 'analyser frequency samples',
  },
]);

// Coverage that a plain widget combination cannot express: repeated widgets,
// the no-widget negative case, source options, and painter ordering.
/**
 * Shape of a hand-authored extra matrix case.
 *
 * @typedef {object} ExtraCase
 * @property {string} id - Stable case identifier such as E001-repeat-widget.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string} description - Why this case exists beyond plain combinations.
 * @property {string} check - Expected-result summary shown to the operator.
 */
/**
 * Frozen cases covering behaviour plain combinations cannot express.
 *
 * These add repeated widgets, the no-widget negative case, source option
 * literals and painter-ordering checks on top of the generated combinations.
 */
export const EXTRAS = Object.freeze([
  {
    id: 'E001-repeat-widget',
    lines: [
      'note("c4 e4").gain(0.02)._pianoroll()',
      'note("g4 b4").gain(0.02)._pianoroll()',
    ],
    description: 'two calls of the same widget on separate source rows',
    check: 'two distinct inline images, each anchored below its own source line',
  },
  {
    id: 'E002-no-widget',
    lines: ['note("c4 e4 g4").gain(0.02)'],
    description: 'no graphics call (negative case)',
    check: 'zero inline images and no unavailable-backend notice',
  },
  {
    id: 'E003-options',
    lines: [
      'note("c4 e4").gain(0.02)._pianoroll({ cycles: 2, playhead: true, vertical: false, labels: true })',
      'note("g4 b4").gain(0.02)._spiral({ size: 220 })',
    ],
    description: 'widget option literals; pianoroll and spiral forward options',
    check: 'both widgets render; options are detected without changing the buffer',
  },
  {
    id: 'E004-transform',
    lines: [
      'note("c4 e4").gain(0.02)._punchcard().color("red")',
      'note("g4 b4").gain(0.02)._pianoroll().color("red")',
    ],
    description: 'post-painter color transformation on punchcard vs pianoroll',
    check: 'punchcard reflects the later .color(); pianoroll uses the call-site color',
  },
]);

/**
 * Enumerate fixed-size groups of items, optionally in every ordering.
 *
 * Recursively collects combinations of exactly `size` distinct items in index
 * order, then, when `ordered` is true, expands each group into all of its
 * permutations. Pure: no filesystem access; nested visits/walks are inline
 * callbacks.
 *
 * @param {WidgetList} items - Items to choose from.
 * @param {number} size - Exact number of items per group.
 * @param {boolean} ordered - Whether to emit permutations instead of combinations.
 * @returns {Array<Widget[]>} Groups of chosen items.
 * @private
 */
function choose(items, size, ordered) {
  /** @type {Widget[][]} */
  const groups = [];
  /** @type {Widget[]} */
  const current = [];
  /**
   * Visit one permutation node.
   * @param {number} start - Index of the first slot to fill.
   * @returns {void} Nothing; visits recursively.
   */
  const visit = (start) => {
    if (current.length === size) {
      groups.push([...current]);
      return;
    }
    for (let index = start; index < items.length; index += 1) {
      current.push(items[index]);
      visit(index + 1);
      current.pop();
    }
  };
  visit(0);
  if (!ordered) return groups;

  // Expand the unordered choices into every distinct ordering (permutations).
  /** @type {Widget[][]} */
  const permutations = [];
  for (const group of groups) {
    const used = new Array(group.length).fill(false);
    /** @type {Widget[]} */
    const item = [];
    /**
     * Walk the full permutation space.
     * @returns {void} Nothing; appends completed groups.
     */
    const walk = () => {
      if (item.length === group.length) {
        permutations.push([...item]);
        return;
      }
      for (let index = 0; index < group.length; index += 1) {
        if (used[index]) continue;
        used[index] = true;
        item.push(group[index]);
        walk();
        item.pop();
        used[index] = false;
      }
    };
    walk();
  }
  return permutations;
}

/**
 * Shape of one generated matrix case.
 *
 * @typedef {object} MatrixCase
 * @property {string} id - Stable case id used in buffers, manifests and logs.
 * @property {'combination'|'extra'} kind - Generated combination or authored extra.
 * @property {number} size - Number of source lines / graphics calls.
 * @property {string[]} widgets - Widget ids, empty for extras.
 * @property {string[]} methods - Graphics method names, empty for extras.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string} check - Expected-result summary shown to the operator.
 * @property {string} [description] - Extra-only explanation of the case.
 */

/**
 * Summary of one case stored in a matrix manifest.
 *
 * @typedef {object} ManifestCase
 * @property {string} id - Case id resolved back to a freshly built case.
 * @property {string} kind - Case kind, `combination` or `extra`.
 * @property {number} size - Number of source lines / graphics calls.
 * @property {string[]} widgets - Widget ids, empty for extras.
 * @property {string[]} methods - Graphics method names, empty for extras.
 * @property {string} check - Expected-result summary.
 */
/**
 * Parsed or generated matrix manifest.
 *
 * @typedef {object} MatrixManifest
 * @property {string} version - Protocol version, checked before use.
 * @property {string} mode - Either `permutations` or `combinations`.
 * @property {string[]} widget_methods - Methods available in the matrix.
 * @property {number} case_count - Number of cases in the manifest.
 * @property {ManifestCase[]} cases - Case summaries in walk order.
 */
/**
 * Parsed CLI options for the matrix wizard.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} generate - Generate matrix files and exit.
 * @property {boolean} list - List cases and exit.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} ordered - Generate permutations instead of combinations.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} results - Explicit JSONL results path.
 */
/**
 * A verdict record appended to the JSONL log.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} [title] - Human-readable case title.
 * @property {number} [size] - Number of graphics calls in the case.
 * @property {string[]} [widgets] - Widget or method ids in the case.
 * @property {string} [status] - Recorded verdict.
 * @property {string} [note] - Optional note or failure reason.
 */
/**
 * Build the deterministic case list.
 *
 * Combines WIDGETS into groups whose size runs from `minSize` to `maxSize`,
 * emitting combinations by default or every permutation when `ordered` is true,
 * then appends EXTRAS. Case ids are prefixed `C` for combinations and `P` for
 * permutations. Pure: no filesystem access and no mutated inputs.
 *
 * @param {object} [options={}] - Build options.
 * @param {boolean} [options.ordered=false] - Use permutations instead of combinations.
 * @param {number} [options.minSize=MIN_SIZE] - Smallest group size.
 * @param {number} [options.maxSize=MAX_SIZE] - Largest group size.
 * @returns {MatrixCase[]} Deterministically ordered cases.
 */
export function buildCases({ ordered = false, minSize = MIN_SIZE, maxSize = MAX_SIZE } = {}) {
  /** @type {MatrixCase[]} */
  const cases = [];
  let number = 0;
  for (let size = minSize; size <= maxSize; size += 1) {
    for (const group of choose(WIDGETS, size, ordered)) {
      number += 1;
      const widgets = group.map((widget) => widget.id);
      cases.push({
        id: `${ordered ? 'P' : 'C'}${String(number).padStart(3, '0')}-${widgets.join('-')}`,
        kind: 'combination',
        size,
        widgets,
        methods: group.map((widget) => widget.method),
        lines: group.map((widget) => widget.pattern),
        check: `one inline PNG below each of the ${size} graphics call(s)`,
      });
    }
  }
  for (const extra of EXTRAS) {
    cases.push({ ...extra, kind: 'extra', size: extra.lines.length, widgets: [], methods: [] });
  }
  return cases;
}

/**
 * Build the manual verification steps for one matrix case.
 *
 * Detects whether the case contains a graphics call, collects the method names
 * from `methods` or by matching call syntax in `lines`, and adds prompts for
 * audio consent when analyser widgets are present. Consent is
 * followed by a re-evaluation step because the session's opening eval is
 * refresh-only and cannot start a set. Pure: returns a string array without
 * printing or writing.
 *
 * @param {MatrixCase} testCase - Case whose lines and methods are inspected.
 * @returns {string[]} Ordered instruction strings.
 */
export function caseSteps(testCase) {
  const hasGraphics = testCase.lines.some((line) => /\._[a-z]+\(/.test(line));
  const methods = testCase.methods.length
    ? testCase.methods.join(', ')
    : (testCase.lines.join(' ').match(/\._[a-z]+\(/g) || []).map((call) => call.slice(1, -1)).join(', ');
  const steps = [];
  if (!hasGraphics) {
    steps.push('Confirm zero inline images appear and no unavailable-backend notice is shown');
  } else {
    steps.push(`Confirm one inline PNG below each graphics call${methods ? `: ${methods}` : ''}`);
  }
  steps.push('Run :StrdlEval if a frame is missing; the source buffer must not change');
  if (testCase.methods.some((method) => ['_scope', '_spectrum'].includes(method))
    || /\._(scope|spectrum)\(/.test(testCase.lines.join(' '))) {
    steps.push('Audio is granted by default; :StrdlEnableAudio is not needed (a baseline frame without a set is not a failure)');
    steps.push('Run :StrdlEval again to start the set; the opening frame is refresh-only');
  }
  steps.push('Run :checkhealth strdl if the backend or runtime looks wrong');
  steps.push('Return with :q, then record the result in the wizard');
  return steps;
}

/**
 * Render one `.strudel` case with @strdl metadata and an inline test sequence.
 *
 * Emits a title, tags, description, numbered steps from caseSteps(), the check
 * summary, a pointer to docs/VISUAL_MATRIX.md, then the source lines. Pure:
 * returns text without writing files.
 *
 * @param {MatrixCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function renderCase(testCase) {
  const suffix = testCase.kind === 'extra' ? testCase.description : `layer ${testCase.size} of ${WIDGETS.length} inline graphics calls`;
  return [
    `// @strdl title: Visual matrix ${testCase.id}`,
    `// @strdl tags: test, visual-matrix, ${testCase.kind === 'extra' ? 'extra' : `size-${testCase.size}`}`,
    `// @strdl description: ${suffix}`,
    `// CASE ${testCase.id} — ${suffix}`,
    '// Manual test sequence:',
    ...caseSteps(testCase).map((step, index) => `//   ${index + 1}. ${step}`),
    `// Check: ${testCase.check}`,
    '// Full matrix: docs/VISUAL_MATRIX.md',
    '',
    ...testCase.lines,
    '',
  ].join('\n');
}

/**
 * Resolve the directory holding generated case files.
 *
 * Combinations live in `cases/`, permutations in `ordered/`, both under
 * `tests/fixtures/visual-matrix` of the chosen root. Pure path computation.
 *
 * @param {object} [options={}] - Path options.
 * @param {boolean} [options.ordered=false] - Select the ordered permutations directory.
 * @param {string} [options.root=REPO_ROOT] - Repository root to resolve from.
 * @returns {string} Absolute directory path.
 */
export function casesDir({ ordered = false, root = REPO_ROOT } = {}) {
  return join(root, 'tests/fixtures/visual-matrix', ordered ? 'ordered' : 'cases');
}

/**
 * Result of loading or generating a matrix.
 *
 * @typedef {object} LoadedMatrix
 * @property {string} dir - Directory containing the generated case files.
 * @property {MatrixCase[]} cases - Cases described by the manifest.
 * @property {MatrixManifest} manifest - Parsed or generated manifest object.
 */

/**
 * Write all case snippets and a manifest. Deterministic and idempotent.
 *
 * Creates the target directory, writes one `.strudel` file per case using
 * renderCase(), and writes `manifest.json` with the protocol version, mode,
 * widget methods, case count and case summaries. Re-running overwrites the
 * same files; no other paths are touched.
 *
 * @param {object} [options={}] - Generation options.
 * @param {boolean} [options.ordered=false] - Generate permutations instead of combinations.
 * @param {string} [options.root=REPO_ROOT] - Repository root to write under.
 * @returns {LoadedMatrix} The directory, cases and generated manifest.
 */
export function generateMatrixFiles({ ordered = false, root = REPO_ROOT } = {}) {
  const cases = buildCases({ ordered });
  const dir = casesDir({ ordered, root });
  mkdirSync(dir, { recursive: true });
  for (const testCase of cases) {
    writeFileSync(join(dir, `${testCase.id}.strudel`), renderCase(testCase));
  }
  const manifest = {
    version: MATRIX_VERSION,
    mode: ordered ? 'permutations' : 'combinations',
    widget_methods: WIDGETS.map((widget) => widget.method),
    case_count: cases.length,
    cases: cases.map(({ id, kind, size, widgets, methods, check }) => ({
      id, kind, size, widgets, methods, check,
    })),
  };
  writeFileSync(join(dir, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`);
  return { dir, cases, manifest };
}

/**
 * Load a previously generated matrix, generating it when absent.
 *
 * Reads `manifest.json` from casesDir(). A missing manifest triggers generation;
 * an unsupported `version` throws rather than being assumed compatible. Each
 * manifest case id is resolved back to a freshly built MatrixCase so stale or
 * unknown ids fail loudly.
 *
 * @param {object} [options={}] - Load options.
 * @param {boolean} [options.ordered=false] - Select the ordered permutations directory.
 * @param {string} [options.root=REPO_ROOT] - Repository root to read from.
 * @returns {LoadedMatrix} The directory, cases and parsed manifest.
 * @throws {Error} When the manifest version is unsupported or an id is unknown.
 */
export function loadCases({ ordered = false, root = REPO_ROOT } = {}) {
  const dir = casesDir({ ordered, root });
  const manifestPath = join(dir, 'manifest.json');
  if (!existsSync(manifestPath)) {
    return generateMatrixFiles({ ordered, root });
  }
  /** @type {MatrixManifest} */
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  if (manifest.version !== MATRIX_VERSION) {
    throw new Error(`unsupported matrix manifest version: ${manifest.version}`);
  }
  const cases = manifest.cases.map((entry) => {
    const testCase = buildCases({ ordered }).find((item) => item.id === entry.id);
    if (!testCase) throw new Error(`unknown matrix case in manifest: ${entry.id}`);
    return testCase;
  });
  return { dir, cases, manifest };
}

/**
 * Append one timestamped result record to a JSONL log.
 *
 * Creates the parent directory when needed and writes a single line containing
 * the matrix version, an ISO timestamp, and the caller's fields spread last so
 * they take precedence over the defaults.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id`, `status` and `note`.
 * @returns {void}
 */
export function appendResult(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: MATRIX_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * Reads `tests/fixtures/visual-matrix/results` under the given root but does not
 * create it; returns an empty array when absent. Only `.jsonl` files are returned,
 * as absolute paths.
 *
 * @param {string} [root=REPO_ROOT] - Repository root to read from.
 * @returns {string[]} Absolute paths of result logs, sorted ascending.
 */
export function resultFiles(root = REPO_ROOT) {
  const dir = join(root, 'tests/fixtures/visual-matrix/results');
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(dir, name));
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * Recognises -h/--help, --generate, --list, --run, --ordered, --no-launch,
 * --resume, --only and --results. Value-taking flags consume the next argv
 * element; an unknown flag or a missing value throws.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Options with boolean flags and nullable string values.
 * @throws {Error} On an unknown option or a missing --only/--results value.
 * @private
 */
function parseArgs(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, generate: false, list: false, run: false, ordered: false,
    noLaunch: false, resume: false, only: null, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    switch (arg) {
      case '-h': case '--help': options.help = true; break;
      case '--generate': options.generate = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--ordered': options.ordered = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[++index]; break;
      case '--results': options.results = argv[++index]; break;
      default: throw new Error(`unknown option: ${arg}`);
    }
  }
  if (options.only === undefined || options.results === undefined) {
    throw new Error('--only and --results each require a value');
  }
  return options;
}

/**
 * Build the CLI help text.
 *
 * Lists every supported flag, the interactive response keys and the matrix
 * procedure document. Pure: returns a string without writing to stdout.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/visual-matrix.mjs [options]',
    '',
    'Generate .strudel cases and, in --run mode, collect manual responses.',
    'Opt-in only; never part of tests/run.sh, make check, or make verify.',
    '',
    '  --generate          write case snippets + manifest and exit',
    '  --list              list case ids and graphics methods',
    '  --run               interactive wizard: launch Neovim, then ask for a result',
    '  --ordered           use all ordered permutations (1236 + extras) instead of',
    '                      the default deduplicated combinations (62 + extras)',
    '  --no-launch         review cases/record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict the wizard to one case id (or id substring)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/VISUAL_MATRIX.md for what to check in each case.',
  ].join('\n');
}

/**
 * Open a generated case buffer in Neovim through the visual session script.
 *
 * Spawns `sh scripts/visual-session.sh` synchronously with inherited stdio and
 * STRDL_VISUAL_FILE / STRDL_VISUAL_CASE environment variables so the child can
 * read the buffer path and case id. Visible and opt-in.
 *
 * @param {MatrixCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on spawn failure or non-zero exit,
 *   otherwise null.
 * @private
 */
function launchNeovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const result = spawnSync('sh', [script], {
    env: { ...process.env, STRDL_VISUAL_FILE: file, STRDL_VISUAL_CASE: testCase.id },
    stdio: 'inherit',
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print a case's detail, temp-buffer path, steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because Neovim's
 * alternate screen can erase the first print.
 *
 * @param {MatrixCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @param {string} label - Heading such as NEXT CASE or TEST THIS CASE.
 * @param {string} file - Absolute path of the generated case buffer.
 * @returns {void}
 * @private
 */
function printCase(testCase, index, total, label, file) {
  const detail = testCase.methods.length ? testCase.methods.join(', ') : (testCase.description || 'no graphics call');
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(label)}: ${cyan(testCase.id)} — ${detail}\n`);
  process.stdout.write(`  ${cyan('file:')}  ${file}\n`);
  for (const step of caseSteps(testCase)) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('check:')} ${testCase.check}\n`);
}

/**
 * Run the interactive visual matrix walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the latest
 * log for passed ids, writes each case buffer into a fresh temp directory
 * (leaving tracked fixtures untouched), launches Neovim unless --no-launch,
 * and prompts for pass/fail/skip/note/relaunch/quit. Every response is appended
 * to the JSONL log; the readline interface and temp directory are closed in a
 * finally block. Quitting early returns the summary recorded so far.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {LoadedMatrix} loaded - Generated or loaded matrix to walk.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or --only matches no case.
 * @private
 */
async function wizard(options, loaded) {
  if (!process.stdin.isTTY) {
    throw new Error('--run needs an interactive terminal; use --generate or --list instead');
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const resultsFile = options.results || join(RESULTS_DIR, `${stamp}.jsonl`);
  mkdirSync(dirname(resultsFile), { recursive: true });

  const passed = new Set();
  if (options.resume) {
    const files = options.results ? [options.results] : resultFiles().slice(-1);
    for (const file of files) {
      if (!existsSync(file)) continue;
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (!line.trim()) continue;
        const record = JSON.parse(line);
        if (record.status === 'pass') passed.add(record.case_id);
      }
    }
  }

  let cases = loaded.cases;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }

  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];

  // Write each case to a fresh temporary buffer, like sidebar-manual, so the
  // wizard always shows the current steps without mutating tracked fixtures.
  const workDir = mkdtempSync(join(tmpdir(), 'strdl-visual-matrix-'));

  process.stdout.write(`${blue('Visual widget matrix:')} ${cases.length} case(s), ${loaded.manifest.mode}\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Next-case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('The opened buffer carries the commands for the current case.\n');
  process.stdout.write('Check criteria: docs/VISUAL_MATRIX.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(workDir, `${testCase.id}.strudel`);
      writeFileSync(file, renderCase(testCase));
      /**
       * Relaunch the current case after a verdict.
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or records a skip.
       */
      const relaunchCase = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            printCase(testCase, index, cases.length, 'TEST THIS CASE', file);
          }
          return;
        }
        const problem = launchNeovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the visual\n`);
        // Neovim's alternate screen can erase the pre-launch print.
        printCase(testCase, index, cases.length, 'TEST THIS CASE', file);
      };
      printCase(testCase, index, cases.length, 'NEXT CASE', file);
      relaunchCase(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunchCase();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write(dim('Stopping early; results so far are saved.\n'));
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question(magenta('  note: '));
          appendResult(resultsFile, { case_id: testCase.id, status: 'note', note });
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
      appendResult(resultsFile, {
        case_id: testCase.id,
        size: testCase.size,
        widgets: testCase.methods.length ? testCase.methods : [testCase.id],
        status,
        ...(note ? { note } : {}),
      });
      totals[status] += 1;
      if (status === 'fail') failures.push(testCase.id);
    }
  } finally {
    prompt.close();
    rmSync(workDir, { recursive: true, force: true });
  }
  return summarize(totals, failures, resultsFile);
}

/**
 * Print pass/fail/skip/note totals, failures and the results path to stdout.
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
 * CLI entry point.
 *
 * Prints help for --help or when no action flag is given, generates and writes
 * the matrix for --generate, prints case ids for --list, and otherwise awaits
 * the interactive wizard. `root` is injectable so tests can use a temporary
 * fixture root instead of the repository.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @param {string} [options.root=REPO_ROOT] - Repository root used for generation/loading.
 * @returns {Promise<void>}
 */
export async function main(argv, /** @type {{root?: string}} */ { root = REPO_ROOT } = {}) {
  const options = parseArgs(argv);
  if (options.help) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (!options.generate && !options.list && !options.run) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.generate) {
    const generated = generateMatrixFiles({ ordered: options.ordered, root });
    process.stdout.write(`Generated ${generated.manifest.case_count} case(s) in ${generated.dir}\n`);
    return;
  }
  const loaded = loadCases({ ordered: options.ordered, root });
  if (options.list) {
    for (const testCase of loaded.cases) {
      process.stdout.write(`${cyan(testCase.id)}  ${testCase.methods.join(' ') || testCase.description || '(no widget)'}\n`);
    }
    return;
  }
  await wizard(options, loaded);
}

/**
 * True when this module is executed as `node scripts/visual-matrix.mjs`.
 *
 * Guards the side-effecting main() call so tests can import the exported
 * helpers without generating files or starting a wizard.
 */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
