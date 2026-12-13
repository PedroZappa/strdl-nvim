#!/usr/bin/env node
// Progressive, human-executed inline _spiral parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/SPIRAL_PARITY_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/spiral-parity/results');
export const CHECKLIST_VERSION = 'strdl/spiral-parity/1';

export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one spiral setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, ids, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many widgets, rapid eval, option overload' },
]);

// No gain here: the pinned painter uses gain as globalAlpha, so a quiet gain
// makes the spiral nearly invisible. Parity cases are refresh-only by default.
const quiet = (pattern) => `note("${pattern}")`;
const spiral = (options) => (options ? `._spiral(${options})` : '._spiral()');

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
export const CASES = Object.freeze([
  {
    id: 'S001-empty', tier: 'T1', step: 1, complexity: 1,
    title: 'no graphics call renders nothing',
    lines: [quiet('c4 e4 g4')],
    steps: [
      'Run :StrdlEval and confirm zero inline images appear',
      'Confirm no unavailable-backend notice is shown',
      'Confirm the buffer text is unchanged',
    ],
    check: 'zero frames and no backend notice without a graphics call',
  },
  {
    id: 'S002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one spiral below its source line',
    lines: [quiet('c4 e4 g4 b4') + spiral()],
    steps: [
      'Run :StrdlEval and confirm one inline PNG below the _spiral line',
      'Confirm the frame is 275x275 with a spiral arm and a playhead',
      'Confirm no error notice appeared and no audio grant is needed',
    ],
    check: 'one 275x275 frame, correct anchor, no audio consent needed',
  },

  {
    id: 'S010-size', tier: 'T2', step: 1, complexity: 3,
    title: 'size changes the canvas and spiral scale',
    lines: [quiet('c4 e4 g4') + spiral('{ size: 320 }')],
    steps: [
      'Evaluate and confirm one 320x320 frame, not 275x275',
      'Confirm the spiral fills the larger canvas without clipping',
    ],
    check: 'the REPL size option reaches both the canvas and the painter',
  },
  {
    id: 'S011-inset', tier: 'T2', step: 2, complexity: 4,
    title: 'inset rotates the starting point',
    lines: [quiet('c4 e4 g4') + spiral('{ inset: 5 }')],
    steps: [
      'Evaluate and compare with S002: the arm must start at a later rotation',
      'Confirm the playhead marker also starts at the new inset',
    ],
    check: 'inset moves both the hap arms and the playhead',
  },
  {
    id: 'S012-stretch', tier: 'T2', step: 3, complexity: 5,
    title: 'stretch changes rotations per cycle',
    lines: [quiet('c4 e4 g4') + spiral('{ stretch: 2 }')],
    steps: [
      'Evaluate and confirm the arm wraps twice as tightly as S002',
      'Confirm the frame stays inside the 275x275 canvas',
    ],
    check: 'stretch scales the spiral rotation',
  },
  {
    id: 'S013-steady', tier: 'T2', step: 4, complexity: 6,
    title: 'steady spins the spiral against a moving playhead',
    lines: [quiet('<c4 e4 g4 b4>*4') + spiral('{ steady: 0.5 }')],
    steps: [
      'Evaluate, then start a set with :StrdlStart and watch several seconds',
      'Confirm the spiral rotates while the playhead advances at a different rate',
    ],
    check: 'steady changes the rotation applied from the live clock',
  },
  {
    id: 'S014-fade', tier: 'T2', step: 5, complexity: 7,
    title: 'fade controls distance opacity',
    lines: [quiet('<c4 e4 g4>*4') + spiral('{ fade: false }')],
    steps: [
      'Evaluate and compare with S002: past and future arms must be equally opaque',
      'Confirm no error notice is reported',
    ],
    check: 'fade forwards to the painter opacity',
  },
  {
    id: 'S015-cap', tier: 'T2', step: 6, complexity: 8,
    title: 'cap changes line endings',
    lines: [quiet('c4 e4 g4') + spiral('{ cap: "round" }')],
    steps: [
      'Evaluate and compare arm ends with the butt default in S002',
      'Confirm the playhead line also uses the round cap',
    ],
    check: 'cap reaches the canvas lineCap setting',
  },
  {
    id: 'S016-thickness', tier: 'T2', step: 7, complexity: 9,
    title: 'thickness widens the arms',
    lines: [quiet('c4 e4 g4') + spiral('{ thickness: 18 }')],
    steps: [
      'Evaluate and confirm visibly wider arms than S002',
      'Confirm the playhead thickness follows the same setting by default',
    ],
    check: 'thickness reaches the painter lineWidth',
  },
  {
    id: 'S017-colors', tier: 'T2', step: 8, complexity: 10,
    title: 'active and playhead colours change',
    lines: [quiet('c4 e4 g4') + spiral('{ activeColor: "#ff0000", playheadColor: "#00ff00" }')],
    steps: [
      'Evaluate and confirm red arms and a green playhead',
      'Confirm a second evaluation keeps the same colours',
    ],
    check: 'colour options reach their respective painter strokes',
  },

  {
    id: 'S020-style-combo', tier: 'T3', step: 1, complexity: 11,
    title: 'geometry and colour settings combine',
    lines: [quiet('c4 e4 g4') + spiral('{ size: 260, inset: 4, stretch: 1.5, thickness: 12, cap: "round", activeColor: "#ffdd00" }')],
    steps: [
      'Evaluate and confirm one 260x260 yellow spiral using every setting',
      'Confirm the playhead remains visible at the new inset',
    ],
    check: 'combined settings apply together on one frame',
  },
  {
    id: 'S021-playhead-combo', tier: 'T3', step: 2, complexity: 12,
    title: 'playhead length, thickness and colour combine',
    lines: [quiet('c4 e4 g4') + spiral('{ inset: 4, playheadLength: 0.2, playheadThickness: 9, playheadColor: "#0000ff" }')],
    steps: [
      'Evaluate and confirm a longer, thicker blue playhead',
      'Confirm the hap arms keep their default colour and thickness',
    ],
    check: 'playhead settings are independent of the hap arms',
  },
  {
    id: 'S022-invalid-values', tier: 'T3', step: 3, complexity: 13,
    title: 'invalid values fall back safely',
    lines: [quiet('c4 e4 g4') + spiral('{ stretch: -1, inset: NaN, cap: "diamond", size: 0 }')],
    steps: [
      'Evaluate and confirm a normal 275x275 frame instead of a blank or corrupt one',
      'Confirm no NaN coordinates or error notice appears',
    ],
    check: 'invalid settings fall back to pinned defaults',
  },

  {
    id: 'S030-two-spirals', tier: 'T4', step: 1, complexity: 14,
    title: 'two spirals keep separate frames',
    lines: [
      quiet('c4 e4 g4') + spiral('{ activeColor: "#ff0000" }'),
      quiet('d4 f4 a4') + spiral('{ activeColor: "#0000ff" }'),
    ],
    steps: [
      'Evaluate and confirm one frame below each source line',
      'Confirm the first arms are red and the second arms are blue',
    ],
    check: 'two occurrences render independently with their own options',
  },
  {
    id: 'S031-explicit-id', tier: 'T4', step: 2, complexity: 15,
    title: 'an explicit id does not hide the arms',
    lines: [
      quiet('c4 e4 g4') + spiral('{ id: 7, activeColor: "#00ff00" }'),
      quiet('d4 f4 a4') + spiral(),
    ],
    steps: [
      'Evaluate and confirm the first line still shows green arms',
      'Confirm both lines have a frame and neither is empty',
    ],
    check: 'the REPL tag filter is dropped for isolated captured haps',
  },
  {
    id: 'S032-mixed-widgets', tier: 'T4', step: 3, complexity: 16,
    title: 'spiral and piano-roll stay on their own lines',
    lines: [
      quiet('c4 e4 g4') + spiral('{ activeColor: "#ff0000" }'),
      quiet('d4 f4 a4') + '._pianoroll()',
    ],
    steps: [
      'Evaluate and confirm a red spiral under the first line and a grid under the second',
      'Confirm neither frame shows the other widget',
    ],
    check: 'mixed widget frames stay independent',
  },

  {
    id: 'S040-re-eval', tier: 'T5', step: 1, complexity: 17,
    title: 're-evaluation replaces the frame in place',
    lines: [quiet('c4 e4 g4') + spiral('{ activeColor: "#ff0000" }')],
    steps: [
      'Evaluate, then edit the colour to #0000ff and evaluate again',
      'Confirm exactly one blue frame remains and the red frame is gone',
    ],
    check: 'a re-evaluated spiral has no stale predecessor',
  },
  {
    id: 'S041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual toggle clears and restores frames',
    lines: [quiet('c4 e4 g4') + spiral()],
    steps: [
      'Evaluate, then run :StrdlVisual off and confirm the frame is cleared',
      'Run :StrdlVisual on and :StrdlEval, then confirm one frame is restored',
    ],
    check: 'disabling visuals clears images and enabling restores them',
  },
  {
    id: 'S042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'frames follow their source line after edits',
    lines: [quiet('c4 e4 g4') + spiral()],
    steps: [
      'Evaluate and note the frame row',
      'Insert three comment lines above the pattern, evaluate, and confirm the frame moved with its line',
      'Confirm no frame remains at the old row',
    ],
    check: 'reserved rows keep the frame anchored to its source',
  },

  {
    id: 'S050-dense-haps', tier: 'STRESS', step: 1, complexity: 20,
    title: 'dense chords produce many spiral arms',
    lines: [`note("<[c3,e3,g3,b3,d4] ~ [d4,f4,a4,c5] ~>*2")${spiral('{ thickness: 10 }')}`],
    steps: [
      'Evaluate and confirm several distinct arms without clipping',
      'Confirm the empty rests leave only the playhead frame',
      'Confirm no dropped frame or error notice',
    ],
    check: 'dense haps yield bounded, readable spiral geometry',
  },
  {
    id: 'S051-seven-widgets', tier: 'STRESS', step: 2, complexity: 21,
    title: 'all seven graphics calls coexist',
    lines: [
      quiet('c4 e4') + '._pianoroll()',
      quiet('d4 f4') + '._punchcard()',
      quiet('e4 g4') + spiral(),
      quiet('f4 a4') + '._scope()',
      quiet('g4 b4') + '._spectrum()',
      quiet('a4 c5') + '._pitchwheel()',
      quiet('b4 d5') + '._animate()',
    ],
    steps: [
      'Evaluate and confirm one frame below each of the seven lines',
      'Confirm the spiral row shows a spiral, not another widget frame',
      'Stop the set and confirm no frames remain',
    ],
    check: 'seven widgets render and clean up independently',
  },
  {
    id: 'S052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid re-evaluation leaves one current frame',
    lines: [quiet('c4 e4 g4') + spiral('{ activeColor: "#00ff00" }')],
    steps: [
      'Run :StrdlEval five times quickly',
      'Confirm one green frame remains with no duplicate or stale frames',
      'Confirm no error notice appeared',
    ],
    check: 'latest eval wins without ghost frames',
  },
  {
    id: 'S053-option-overload', tier: 'STRESS', step: 4, complexity: 23,
    title: 'every documented option at once',
    lines: [quiet('c4 e4 g4') + spiral('{ size: 300, inset: 4, stretch: 1.5, thickness: 14, cap: "round", padding: 1, steady: 0.96, fade: false, activeColor: "#ffdd00", inactiveColor: "#884400", colorizeInactive: true, playheadLength: 0.1, playheadThickness: 8, playheadColor: "#00ff00" }')],
    steps: [
      'Evaluate and confirm one valid 300x300 frame using all settings',
      'Confirm the playhead is green and the arms are yellow',
      'Confirm a second evaluation is stable',
    ],
    check: 'all documented settings are accepted together',
  },
]);

export function render_case_buffer(testCase) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Spiral parity ${testCase.id}`,
    '// @strdl tags: test, spiral, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SPIRAL_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           start a set only for the live rotation case',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/spiral-parity.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',

  ].join('\n');
}

function print_case(testCase, index, total) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  process.stdout.write(`\n[${index + 1}/${total}] Tier ${testCase.tier} — ${tier.title}: ${testCase.id} — ${testCase.title}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  CHECK: ${testCase.check}\n`);
}

function parse_args(argv) {
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, stress: false, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    switch (argv[index]) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--stress': options.stress = true; break;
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

function usage() {
  return [
    'Usage: node scripts/spiral-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _spiral parity checks. Tiers T1..T5 add',
    'complexity one step at a time; STRESS runs last. Opt-in only: never part of',
    'tests/run.sh, make check, make verify, or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T5 or STRESS)',
    '  --stress            shorthand for --tier STRESS',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/SPIRAL_PARITY_MANUAL.md for the full procedure.',
  ].join('\n');
}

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

export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.only) {
    cases = cases.filter((testCase) => testCase.id.includes(options.only));
    if (cases.length === 0) throw new Error(`no case matches --only ${options.only}`);
  } else if (options.tier || options.stress) {
    const tier = options.stress ? 'STRESS' : options.tier;
    cases = cases.filter((testCase) => testCase.tier === tier);
    if (cases.length === 0) throw new Error(`no case matches --tier ${tier}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  return cases;
}

function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\nResult: ${totals.pass} pass, ${totals.fail} fail, ${totals.skip} skip, ${totals.note} note\n`);
  if (failures.length > 0) process.stdout.write(`Failures: ${failures.join(', ')}\n`);
  process.stdout.write(`Saved: ${resultsFile}\n`);
}

async function wizard(options) {
  if (!process.stdin.isTTY) {
    throw new Error('--run needs an interactive terminal; use --list or --help instead');
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const resultsFile = options.results || join(RESULTS_DIR, `${stamp}.jsonl`);
  mkdirSync(dirname(resultsFile), { recursive: true });

  const passed = new Set();
  if (options.resume) {
    const files = options.results ? [options.results] : result_files().slice(-1);
    for (const file of files) {
      if (!existsSync(file)) continue;
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (!line.trim()) continue;
        const record = JSON.parse(line);
        if (record.status === 'pass') passed.add(record.case_id);
      }
    }
  }

  const cases = select_cases(options, passed);
  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-spiral-parity-'));

  process.stdout.write(`Spiral parity walk: ${cases.length} case(s)\n`);
  process.stdout.write(`Results: ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Most cases are refresh-only; only S013 needs :StrdlStart for live rotation.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SPIRAL_PARITY_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write('  --no-launch: case details repeated instead of opening Neovim.\n');
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  WARN:  ${problem}; record skip if unrelated to the visual\n`);
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question('  [p]ass/[f]ail/[s]kip/[n]ote/[r]elaunch/[q]uit: ')).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunch_case();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write('Stopping early; results so far are saved.\n');
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question('  note: ');
          append_result(resultsFile, { case_id: testCase.id, status: 'note', note });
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

export async function main(argv) {
  const options = parse_args(argv);
  if (options.help || (!options.list && !options.run)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const tier of TIERS) {
      process.stdout.write(`\n${tier.id} — ${tier.title} (${tier.focus})\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id}  ${testCase.title}\n`);
      }
    }
    return;
  }
  return wizard(options);
}

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
