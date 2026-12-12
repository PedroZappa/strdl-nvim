#!/usr/bin/env node
// Progressive, human-executed inline _scope parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/SCOPE_PARITY_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/scope-parity/results');
export const CHECKLIST_VERSION = 'strdl/scope-parity/1';

export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one scope setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, tags, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many widgets, rapid eval, option overload' },
]);

// No gain here: the painter applies gain to globalAlpha, so a quiet gain
// makes notes 2% opaque and invisible. Parity cases are refresh-only, so no
// audio is started and no gain suppression is needed.
const quiet = (pattern) => `note("${pattern}")`;
const scope = (options) => (options ? `._scope(${options})` : '._scope()');
const spectrum = (options) => (options ? `._spectrum(${options})` : '._spectrum()');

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
    title: 'one flat scope below its source line',
    lines: [quiet('c4 e4 g4 b4') + scope()],
    steps: [
      'With audio not granted, run :StrdlEval and confirm one inline PNG below the _scope line',
      'Confirm the frame is a flat line at three quarters height, not a stale waveform',
      'Confirm no error notice appeared and no audio started',
    ],
    check: 'one baseline frame, correct anchor, no audio consent needed',
  },

  {
    id: 'S010-color', tier: 'T2', step: 1, complexity: 3,
    title: 'colour changes the waveform stroke',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }')],
    steps: [
      'Grant audio with :StrdlEnableAudio, restart the session if needed, and evaluate',
      'Confirm the waveform is red rather than white',
      'Confirm a second evaluation keeps the same stroke colour',
    ],
    check: 'the colour setting reaches the canvas stroke',
  },
  {
    id: 'S011-thickness', tier: 'T2', step: 2, complexity: 4,
    title: 'thickness changes the stroke width',
    lines: [quiet('c4 e4 g4 b4') + scope('{ thickness: 8 }')],
    steps: [
      'Grant audio and compare with S010: the line must be visibly thicker',
      'Confirm the still-baseline frame without audio is thicker too',
    ],
    check: 'thickness affects both the waveform and the baseline',
  },
  {
    id: 'S012-scale', tier: 'T2', step: 3, complexity: 5,
    title: 'scale changes the vertical amplitude',
    lines: [quiet('c4 e4 g4 b4') + scope('{ scale: 0.9 }')],
    steps: [
      'Grant audio and confirm the trace fills more of the frame than the default',
      'Confirm the trace stays inside the canvas without clipping at the edges',
    ],
    check: 'a larger scale expands the waveform vertically',
  },
  {
    id: 'S013-pos', tier: 'T2', step: 4, complexity: 6,
    title: 'pos moves the centre line',
    lines: [quiet('c4 e4 g4 b4') + scope('{ pos: 0.2 }')],
    steps: [
      'Without audio, confirm the baseline sits near the top of the frame',
      'Grant audio and confirm the waveform is centred on that same line',
    ],
    check: 'pos moves the baseline and waveform together',
  },
  {
    id: 'S014-trigger', tier: 'T2', step: 5, complexity: 7,
    title: 'trigger aligns on a falling crossing',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.2 }')],
    steps: [
      'Grant audio and compare with the default trigger',
      'Confirm the waveform starts at a falling crossing rather than a fixed sample',
      'Confirm no error is reported when the pattern has no matching crossing',
    ],
    check: 'trigger changes alignment without breaking the frame',
  },
  {
    id: 'S015-align', tier: 'T2', step: 6, complexity: 8,
    title: 'align false disables trigger seeking',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.2, align: false }')],
    steps: [
      'Grant audio and compare with S014: the trace must start at sample zero',
      'Confirm both frames render at the same size',
    ],
    check: 'align false starts at sample zero even with a trigger set',
  },
  {
    id: 'S016-smear', tier: 'T2', step: 7, complexity: 9,
    title: 'smear is accepted without failing evaluation',
    lines: [quiet('c4 e4 g4 b4') + scope('{ smear: 0.5 }')],
    steps: [
      'Grant audio and confirm the frame keeps updating',
      'Confirm no parse or evaluation error appears',
    ],
    check: 'smear is parsed by the upstream pattern without breaking capture',
  },
  {
    id: 'S017-trigger-boundary', tier: 'T2', step: 8, complexity: 10,
    title: 'an unreachable trigger falls back to the first sample',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.99 }')],
    steps: [
      'Grant audio and confirm the waveform still renders with no error',
      'Confirm the trace starts at sample zero rather than being blank',
    ],
    check: 'a trigger with no falling crossing falls back safely',
  },

  {
    id: 'S020-style-combo', tier: 'T3', step: 1, complexity: 11,
    title: 'colour and thickness together',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#00ff00", thickness: 6 }')],
    steps: [
      'Grant audio and confirm one thick green trace',
      'Confirm the baseline without audio is also thick and green',
    ],
    check: 'combined style options produce one coherent frame',
  },
  {
    id: 'S021-window-combo', tier: 'T3', step: 2, complexity: 12,
    title: 'pos, scale and trigger together',
    lines: [quiet('c4 e4 g4 b4') + scope('{ pos: 0.35, scale: 0.6, trigger: 0.1 }')],
    steps: [
      'Grant audio and confirm the trace is centred low with a larger amplitude',
      'Confirm the waveform still starts at the first falling crossing',
    ],
    check: 'position, amplitude and alignment compose correctly',
  },
  {
    id: 'S022-style-align-combo', tier: 'T3', step: 3, complexity: 13,
    title: 'colour with alignment disabled',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", align: false }')],
    steps: [
      'Grant audio and confirm a yellow trace starting at sample zero',
      'Confirm the frame keeps its size and anchor after re-evaluation',
    ],
    check: 'style and alignment compose without an explicit id',
  },

  {
    id: 'S030-two-scopes', tier: 'T4', step: 1, complexity: 14,
    title: 'two scopes read separate analysers',
    lines: [
      quiet('c4 e4') + scope(),
      quiet('g4 b4') + scope(),
    ],
    steps: [
      'Grant audio and confirm one frame under each source line',
      'Confirm the two waveforms are not identical copies of analyser 1',
      'Scroll and confirm each frame stays with its own line',
    ],
    check: 'automatic occurrence ids keep two scopes independent',
  },
  {
    id: 'S031-scope-spectrum', tier: 'T4', step: 2, complexity: 15,
    title: 'scope and spectrum coexist',
    lines: [
      quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }'),
      quiet('c4 e4 g4 b4') + spectrum('{ color: "#00ff00" }'),
    ],
    steps: [
      'Grant audio and confirm a red scope frame and a green spectrum frame',
      'Confirm each frame sits below its own graphics line',
      'Confirm disabling visuals clears both frames',
    ],
    check: 'mixed analyser widgets render independently',
  },
  {
    id: 'S032-same-line', tier: 'T4', step: 3, complexity: 16,
    title: 'two scope calls on one source line',
    lines: [
      quiet('c2 e2') + scope('{ color: "#ff0000" }') + scope('{ color: "#0000ff" }'),
      quiet('g5 b5') + scope(),
    ],
    steps: [
      'Grant audio and confirm two frames under the first line and one under the second',
      'Confirm the two frames on the first line keep distinct colours',
      'Confirm no frame drifts to the other source line after scrolling',
    ],
    check: 'repeated calls on one line keep per-occurrence tags and colours',
  },

  {
    id: 'S040-edit', tier: 'T5', step: 1, complexity: 17,
    title: 'editing options refreshes the same frame',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }')],
    steps: [
      'Grant audio, evaluate, then change the colour to "#0000ff" and re-evaluate',
      'Confirm one frame remains under the line and its stroke is now blue',
      'Confirm no ghost frame or error notice survives the edit',
    ],
    check: 'latest-wins evaluation replaces the earlier scope frame in place',
  },
  {
    id: 'S041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual gate clears and restores the frame',
    lines: [quiet('c4 e4 g4 b4') + scope()],
    steps: [
      'Run :StrdlVisual off and confirm the frame is removed',
      'Run :StrdlVisual on and re-evaluate, then confirm exactly one frame returns',
      'Confirm audio is unaffected by the visual toggle',
    ],
    check: 'the visual gate clears and restores frames without duplication',
  },
  {
    id: 'S042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'placement survives scrolling',
    lines: [
      '// padding above',
      '// padding above',
      quiet('c4 e4 g4 b4') + scope('{ pos: 0.4 }'),
      '// padding below',
      '// padding below',
    ],
    steps: [
      'Confirm the frame sits below the graphics line, not on top of it',
      'Scroll up and down several times and confirm the frame follows its source line',
      'Confirm no image is left behind at the old screen row',
    ],
    check: 'reserved virtual rows keep the frame anchored while scrolling',
  },

  {
    id: 'S050-dense-signal', tier: 'STRESS', step: 1, complexity: 20,
    title: 'a dense pattern still produces a bounded frame',
    lines: [quiet('c4 d4 e4 f4 g4 a4 b4 c5 d5 e5 f5 g5 a5 b5 c6') + scope('{ scale: 0.5 }')],
    steps: [
      'Grant audio and confirm the trace keeps animating without errors',
      'Confirm the frame stays 500x60 and does not cover the next line',
      'Confirm no notice about oversize frames appears',
    ],
    check: 'dense audio stays inside the bounded scope frame',
  },
  {
    id: 'S051-many-widgets', tier: 'STRESS', step: 2, complexity: 21,
    title: 'seven graphics calls in one buffer',
    lines: [
      quiet('c4 e4') + scope('{ color: "#ff0000" }'),
      quiet('g4 b4') + scope('{ pos: 0.3 }'),
      quiet('c5 e5') + spectrum('{ color: "#00ff00" }'),
      quiet('g5 b5') + scope('{ thickness: 5 }'),
      quiet('c4 g4') + '._pianoroll()',
      quiet('e4 b4') + '._pitchwheel()',
      quiet('c3 g3') + '._spiral()',
    ],
    steps: [
      'Confirm one frame per graphics line and no duplicate frames',
      'Confirm each scope shows its own settings and analyser signal',
      'Confirm no frame drifts into the neighbouring line after scrolling',
    ],
    check: 'maximum widget stack keeps independent ids, keys and anchors',
  },
  {
    id: 'S052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid repeated evaluation',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", pos: 0.25 }')],
    steps: [
      'Run :StrdlEval ten times in quick succession',
      'Confirm only one frame remains under the line when evaluation settles',
      'Confirm no stale trace, duplicate image, or error notice remains',
    ],
    check: 'latest-wins evaluation leaves exactly one correct scope frame',
  },
  {
    id: 'S053-option-stress', tier: 'STRESS', step: 4, complexity: 23,
    title: 'quoted values and many keys',
    lines: [
      quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", thickness: 4, scale: 0.5, pos: 0.4, trigger: 0.2, align: true, smear: 0.25 }'),
      quiet('c5 e5') + scope('{ color: "#4444ff", pos: 0.6 }'),
    ],
    steps: [
      'Confirm both frames render and the quoted colour does not truncate the call',
      'Edit the first call’s colour and re-evaluate three times',
      'Confirm no stale frame, ghost, or evaluation error survives the edits',
    ],
    check: 'quoted commas, seven keys and repeated edits stay stable',
  },
]);

export function render_case_buffer(testCase) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Scope parity ${testCase.id}`,
    '// @strdl tags: test, scope, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SCOPE_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           restart the hidden runtime only if it stopped',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/scope-parity.mjs --only ${testCase.id} --run`,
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
    'Usage: node scripts/scope-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _scope parity checks. Tiers T1..T5 add',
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
    'See docs/SCOPE_PARITY_MANUAL.md for the full procedure.',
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-scope-parity-'));

  process.stdout.write(`Scope parity walk: ${cases.length} case(s)\n`);
  process.stdout.write(`Results: ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Waveform cases need :StrdlEnableAudio; baseline cases do not.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SCOPE_PARITY_MANUAL.md\n\n');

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
        // Neovim's alternate screen can erase the pre-launch print.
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
  await wizard(options);
}

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
