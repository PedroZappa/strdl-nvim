#!/usr/bin/env node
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

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const FIXTURE_ROOT = join(REPO_ROOT, 'tests/fixtures/visual-matrix');
export const RESULTS_DIR = join(FIXTURE_ROOT, 'results');
export const MATRIX_VERSION = 'strdl/visual-matrix/1';
export const MIN_SIZE = 1;
export const MAX_SIZE = 5;

// The seven user-triggerable inline visuals. Both this list and the hidden
// page's GRAPHIC_METHODS must stay in sync (docs/PLUGIN_SKELETON.md section 4).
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
  {
    id: 'animate',
    method: '_animate',
    pattern: 'note("<c4 e4 g4>*2").s("sawtooth").gain(0.02)._animate({ smear: 0.5 })',
    data: 'upstream Pattern.animate (plugin-specific)',
  },
]);

// Coverage that a plain widget combination cannot express: repeated widgets,
// the no-widget negative case, source options, and painter ordering.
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
      'note("g4 b4").s("sawtooth").gain(0.02)._animate({ smear: -0.5 })',
    ],
    description: 'widget option literals; only _animate smear is read today',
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

function choose(items, size, ordered) {
  const groups = [];
  const current = [];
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
  const permutations = [];
  for (const group of groups) {
    const used = new Array(group.length).fill(false);
    const item = [];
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

/** Build the deterministic case list. Pure: no filesystem access. */
export function buildCases({ ordered = false, minSize = MIN_SIZE, maxSize = MAX_SIZE } = {}) {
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

/** Case-specific commands shown in the buffer and in the wizard output. */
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
  if (testCase.methods.some((method) => ['_scope', '_spectrum', '_animate'].includes(method))
    || /\._(scope|spectrum|animate)\(/.test(testCase.lines.join(' '))) {
    steps.push('Run :StrdlEnableAudio for real analyser data (a baseline frame without audio is not a failure)');
  }
  steps.push('Run :checkhealth strdl if the backend or runtime looks wrong');
  steps.push('Return with :q, then record the result in the wizard');
  return steps;
}

/** Render one .strudel case with @strdl metadata and an inline test sequence. */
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

export function casesDir({ ordered = false, root = REPO_ROOT } = {}) {
  return join(root, 'tests/fixtures/visual-matrix', ordered ? 'ordered' : 'cases');
}

/** Write all case snippets and a manifest. Deterministic and idempotent. */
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

export function loadCases({ ordered = false, root = REPO_ROOT } = {}) {
  const dir = casesDir({ ordered, root });
  const manifestPath = join(dir, 'manifest.json');
  if (!existsSync(manifestPath)) {
    return generateMatrixFiles({ ordered, root });
  }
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

export function appendResult(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: MATRIX_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

export function resultFiles(root = REPO_ROOT) {
  const dir = join(root, 'tests/fixtures/visual-matrix/results');
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(dir, name));
}

function parseArgs(argv) {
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
    '  --ordered           use all ordered permutations (3619 + extras) instead of',
    '                      the default deduplicated combinations (119 + extras)',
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

function printCase(testCase, index, total, label, file) {
  const detail = testCase.methods.length ? testCase.methods.join(', ') : (testCase.description || 'no graphics call');
  process.stdout.write(`\n[${index + 1}/${total}] ${label}: ${testCase.id} — ${detail}\n`);
  process.stdout.write(`  file:  ${file}\n`);
  for (const step of caseSteps(testCase)) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  check: ${testCase.check}\n`);
}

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
    cases = cases.filter((testCase) => testCase.id.includes(options.only));
    if (cases.length === 0) throw new Error(`no case matches --only ${options.only}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }

  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];

  // Write each case to a fresh temporary buffer, like sidebar-manual, so the
  // wizard always shows the current steps without mutating tracked fixtures.
  const workDir = mkdtempSync(join(tmpdir(), 'strdl-visual-matrix-'));

  process.stdout.write(`Visual widget matrix: ${cases.length} case(s), ${loaded.manifest.mode}\n`);
  process.stdout.write(`Results: ${resultsFile}\n`);
  process.stdout.write('Next-case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('The opened buffer carries the commands for the current case.\n');
  process.stdout.write('Check criteria: docs/VISUAL_MATRIX.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(workDir, `${testCase.id}.strudel`);
      writeFileSync(file, renderCase(testCase));
      const relaunchCase = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write('  --no-launch: case details repeated instead of opening Neovim.\n');
            printCase(testCase, index, cases.length, 'TEST THIS CASE', file);
          }
          return;
        }
        const problem = launchNeovim(testCase, file);
        if (problem) process.stdout.write(`  WARN:  ${problem}; record skip if unrelated to the visual\n`);
        // Neovim's alternate screen can erase the pre-launch print.
        printCase(testCase, index, cases.length, 'TEST THIS CASE', file);
      };
      printCase(testCase, index, cases.length, 'NEXT CASE', file);
      relaunchCase(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question('  [p]ass/[f]ail/[s]kip/[n]ote/[r]elaunch/[q]uit: ')).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunchCase();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write('Stopping early; results so far are saved.\n');
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question('  note: ');
          appendResult(resultsFile, { case_id: testCase.id, status: 'note', note });
          totals.note += 1;
          continue;
        }
        if (Object.hasOwn(responses, answer)) {
          status = responses[answer];
          continue;
        }
        process.stdout.write('  Enter p, f, s, n, r, or q.\n');
      }

      const note = status === 'pass' ? '' : (await prompt.question('  reason (optional): ')).trim();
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

function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\nResult: ${totals.pass} pass, ${totals.fail} fail, ${totals.skip} skip, ${totals.note} note\n`);
  if (failures.length > 0) process.stdout.write(`Failures: ${failures.join(', ')}\n`);
  process.stdout.write(`Saved: ${resultsFile}\n`);
}

export async function main(argv, { root = REPO_ROOT } = {}) {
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
      process.stdout.write(`${testCase.id}  ${testCase.methods.join(' ') || testCase.description || '(no widget)'}\n`);
    }
    return;
  }
  await wizard(options, loaded);
}

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
