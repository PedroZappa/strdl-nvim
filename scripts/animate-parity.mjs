#!/usr/bin/env node
/**
 * Opt-in progressive human parity walk for the inline `_animate` widget.
 *
 * @module scripts.animate-parity
 */
// Progressive, human-executed inline animate parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/ANIMATE_PARITY_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/animate-parity/results');
export const CHECKLIST_VERSION = 'strdl/animate-parity/1';

export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one animate setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, ids, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many notes, many widgets, rapid eval, option overload' },
]);

// No gain here: the pinned painter uses gain as globalAlpha, so a quiet gain
// makes notes hard to see. Parity cases are refresh-only by default.
/**
 * Build a refresh-only note pattern for a parity case.
 *
 * @param {string} pattern - Mini-notation fragment.
 * @returns {string} Strudel source for the pattern.
 */
const quiet = (pattern) => `note("${pattern}")`;
/**
 * Build the graphics call for a parity case.
 *
 * @param {string} [options] - Literal option object source.
 * @returns {string} Strudel source for the call.
 */
const call = (options) => (options ? `._animate(${options})` : '._animate()');

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
export const CASES = Object.freeze([
  {
    id: 'A001-empty', tier: 'T1', step: 1, complexity: 1,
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
    id: 'A002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one animate frame below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4') + '._animate()'],
    steps: [
      'Run :StrdlEval and confirm one inline PNG below the _animate line',
      'Confirm the frame is 500x60 and shows moving shapes after :StrdlStart',
      'Confirm no plugin-only _animate call reaches Strudel as an error and no audio grant is needed',
    ],
    check: 'one 500x60 frame, correct anchor, marker stripped before evaluation',
  },

  {
    id: 'A010-smear-zero', tier: 'T2', step: 1, complexity: 3,
    title: 'smear zero keeps full trails',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: 0 })'],
    steps: [
      'Start a set and confirm trails persist between frames',
      'Confirm no error notice is reported',
    ],
    check: 'smear 0 forwards the fully opaque trail colour',
  },
  {
    id: 'A011-smear-half', tier: 'T2', step: 2, complexity: 4,
    title: 'half smear fades older frames',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: 0.5 })'],
    steps: [
      'Start a set and confirm older shapes fade compared with A010',
      'Confirm the frame stays 500x60',
    ],
    check: 'smear 0.5 reaches the upstream painter',
  },
  {
    id: 'A012-smear-one', tier: 'T2', step: 3, complexity: 5,
    title: 'full smear clears each frame',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: 1 })'],
    steps: [
      'Start a set and confirm no trail accumulates between frames',
      'Confirm the shapes still move',
    ],
    check: 'smear 1 forwards a fully transparent trail colour',
  },
  {
    id: 'A013-negative', tier: 'T2', step: 4, complexity: 6,
    title: 'negative smear is clamped',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: -0.5 })'],
    steps: [
      'Start a set and confirm the frame matches A010 rather than an error',
      'Confirm no evaluation error is reported',
    ],
    check: 'negative smear clamps to the zero trail setting',
  },
  {
    id: 'A014-over-one', tier: 'T2', step: 5, complexity: 7,
    title: 'oversized smear is clamped',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: 2 })'],
    steps: [
      'Start a set and confirm the frame matches A012',
      'Confirm no error notice is shown',
    ],
    check: 'smear above one clamps to the clear-every-frame setting',
  },
  {
    id: 'A015-invalid', tier: 'T2', step: 6, complexity: 8,
    title: 'invalid smear falls back to the default',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: "x" })'],
    steps: [
      'Start a set and confirm the frame matches A011',
      'Confirm the marker is still stripped before evaluation',
    ],
    check: 'a non-numeric smear uses the pinned default',
  },
  {
    id: 'A016-no-options', tier: 'T2', step: 7, complexity: 9,
    title: 'bare animate call uses the default',
    lines: [quiet('c4 e4 g4') + '._animate()'],
    steps: [
      'Start a set and confirm the trail matches A011',
      'Confirm the buffer text is unchanged',
    ],
    check: 'an option-free marker uses smear 0.5',
  },
  {
    id: 'A017-multiline', tier: 'T2', step: 8, complexity: 10,
    title: 'formatted multiline options are detected',
    lines: [
      quiet('c4 e4 g4'),
      '  ._animate({',
      '    smear: 0.75,',
      '  })',
    ],
    steps: [
      'Evaluate and confirm one frame below the _animate line',
      'Start a set and confirm the trail is between A010 and A012',
    ],
    check: 'formatter-produced option blocks keep their smear value',
  },

  {
    id: 'A020-with-pianoroll', tier: 'T3', step: 1, complexity: 11,
    title: 'animate beside a pattern painter',
    lines: [
      quiet('c4 e4') + '._pianoroll()',
      quiet('g4 b4') + '._animate({ smear: 0.5 })',
    ],
    steps: [
      'Start a set and confirm both frames render on their own rows',
      'Confirm the piano-roll notes and animate shapes are independent',
    ],
    check: 'the fullscreen animate shim does not capture other widgets',
  },
  {
    id: 'A021-transform', tier: 'T3', step: 2, complexity: 12,
    title: 'trailing color transform survives marker stripping',
    lines: [quiet('c4 e4 g4') + '._animate({ smear: 0.5 }).color("red")'],
    steps: [
      'Evaluate and confirm one frame with no parse error',
      'Confirm the source line keeps the color call',
    ],
    check: 'only the animate marker is removed, not trailing transforms',
  },
  {
    id: 'A022-all-options', tier: 'T3', step: 3, complexity: 13,
    title: 'the only documented option on one call',
    lines: [quiet('<c4 e4 g4 b4>*2') + '._animate({ smear: 0.25 })'],
    steps: [
      'Start a set and confirm the trail is lighter than A011',
      'Confirm no error notice is reported',
    ],
    check: 'the single animate option is forwarded and rendered',
  },

  {
    id: 'A030-two-animates', tier: 'T4', step: 1, complexity: 14,
    title: 'two animate markers share one hidden canvas',
    lines: [
      quiet('c4 e4') + '._animate({ smear: 0 })',
      quiet('g4 b4') + '._animate({ smear: 1 })',
    ],
    steps: [
      'Evaluate and confirm one animate frame keyed _animate:0',
      'Confirm the frame follows the last evaluated marker rather than producing two images',
      'Confirm this is the documented boundary, not a missing widget',
    ],
    check: 'multiple animate calls collapse to one upstream canvas frame',
  },
  {
    id: 'A031-mixed-widgets', tier: 'T4', step: 2, complexity: 15,
    title: 'animate with scope and spiral',
    lines: [
      quiet('c4 e4') + '._animate({ smear: 0.5 })',
      quiet('g4 b4') + '._spiral()',
    ],
    steps: [
      'Start a set and confirm both frames remain on their own rows',
      'Confirm no image from one widget is painted into the other',
    ],
    check: 'animate coexists with other graphics widgets',
  },
  {
    id: 'A032-bare-call', tier: 'T4', step: 3, complexity: 16,
    title: 'standalone _animate call',
    lines: ['_animate({ smear: 0.5 })'],
    steps: [
      'Evaluate and confirm one frame with a stable label',
      'Confirm the source buffer is unchanged and no error is reported',
    ],
    check: 'bare markers are detected and stripped from Strudel code',
  },

  {
    id: 'A040-reevaluate', tier: 'T5', step: 1, complexity: 17,
    title: 're-evaluation rebuilds the animate hook',
    lines: [quiet('c4 e4') + '._animate({ smear: 0.5 })'],
    steps: [
      'Start a set, then change smear to 1 and re-evaluate',
      'Confirm the trail changes without a second canvas or stale rAF loop',
    ],
    check: 're-evaluation tears down and reinstalls the hidden canvas',
  },
  {
    id: 'A041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual toggle clears and restores the frame',
    lines: [quiet('c4 e4') + '._animate({ smear: 0.5 })'],
    steps: [
      'Run :StrdlVisual off and confirm the frame is removed',
      'Run :StrdlVisual on and :StrdlEval and confirm it returns',
    ],
    check: 'the visual gate controls inline frames only',
  },
  {
    id: 'A042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'frame follows its source line when scrolling',
    lines: [
      quiet('c4') + '._animate({ smear: 0.5 })',
      quiet('e4') + '._pianoroll()',
      quiet('g4') + '._animate({ smear: 0 })',
    ],
    steps: [
      'Insert blank lines above the pattern and re-evaluate',
      'Scroll and confirm the animate frame hides and returns with its line',
      'Confirm only one animate frame exists after the scroll',
    ],
    check: 'animate placement follows source rows without leaking frames',
  },

  {
    id: 'A050-long-pattern', tier: 'STRESS', step: 1, complexity: 20,
    title: 'dense pattern stress',
    lines: [quiet('<c4 e4 g4 b4 c5 e5 g5 b5>*2') + '._animate({ smear: 0.5 })'],
    steps: [
      'Start a set and confirm a readable frame with many shapes',
      'Confirm no error or oversize canvas notice',
    ],
    check: 'dense events stay bounded in the hidden canvas',
  },
  {
    id: 'A051-many-widgets', tier: 'STRESS', step: 2, complexity: 21,
    title: 'animate with four other widgets',
    lines: [
      quiet('c4') + '._animate({ smear: 0.5 })',
      quiet('e4') + '._pianoroll()',
      quiet('g4') + '._spiral()',
      quiet('b4') + '._punchcard()',
      quiet('c5') + '._pitchwheel()',
    ],
    steps: [
      'Start a set and confirm five frames on five rows',
      'Confirm the animate frame still uses one shared hidden canvas',
    ],
    check: 'maximum widget stack keeps independent anchors',
  },
  {
    id: 'A052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid re-evaluation keeps one hook',
    lines: [quiet('c4 e4') + '._animate({ smear: 0.25 })'],
    steps: [
      'Run :StrdlEval three times in quick succession',
      'Confirm one frame remains and the animation does not double in speed',
    ],
    check: 'latest-wins evaluation does not stack rAF loops',
  },
  {
    id: 'A053-smear-stress', tier: 'STRESS', step: 4, complexity: 23,
    title: 'all smear values with edits and scrolling',
    lines: [
      quiet('c4 e4 g4') + '._animate({ smear: 0 })',
      quiet('b4 c5 e5') + '._animate({ smear: 1 })',
    ],
    steps: [
      'Start a set, edit both smear values, and re-evaluate three times',
      'Scroll past both lines and back; confirm one frame returns at its row',
      'Confirm no stale frame, ghost, or evaluation error survives',
    ],
    check: 'smear extremes, edits and scrolling stay stable',
  },

]);

/**
 * Render the Strudel buffer for one parity case.
 *
 * @private
 */
export function render_case_buffer(testCase) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Animate parity ${testCase.id}`,
    '// @strdl tags: test, spiral, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/ANIMATE_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           start a set only for the live rotation case',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/animate-parity.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',

  ].join('\n');
}

/**
 * Print one case id, steps and check criterion.
 *
 * @private
 */
function print_case(testCase, index, total) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags for the parity wizard.
 *
 * @private
 */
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

/**
 * Return the CLI help text.
 *
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/animate-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _animate parity checks. Tiers T1..T5 add',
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
    'See docs/ANIMATE_PARITY_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open the isolated visual session for a case.
 *
 * Audio consent is granted by default; a case with `no_audio` opts out so its
 * baseline check stays valid.
 *
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
    STRDL_VISUAL_AUDIO: testCase.no_audio ? '0' : '1',
  };
  const result = spawnSync('sh', [script], { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved result logs, oldest first.
 *
 * @private
 */
export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one JSONL verdict record.
 *
 * @private
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Filter the catalog by id, tier, stress or resume.
 *
 * @private
 */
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

/**
 * Print the final verdict counts and result path.
 *
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive parity walk.
 *
 * @private
 */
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-animate-parity-'));

  process.stdout.write(`${blue('Animate parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Audio is granted by default; the baseline case opts out of audio consent.\n');
  process.stdout.write('Baseline cases are refresh-only; start a set for the smear cases that need moving shapes.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/ANIMATE_PARITY_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the visual\n`);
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
 * Dispatch CLI options to listing or the wizard.
 *
 * @private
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
