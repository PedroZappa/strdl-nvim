#!/usr/bin/env node
/**
 * Opt-in human walk for Wave 1 genre preset instruments and GM soundfont
 * behaviour, covering the checks deterministic tests cannot perform: audibility,
 * genre fit, timbral masking, loudness/headroom, on-demand font fetch, silence
 * diagnostics and register hazards. Never part of `tests/run.sh`, `make check`,
 * `make verify` or CI.
 *
 * @module scripts.genre-presets-wizard
 */

import { spawnSync } from 'node:child_process';
import { appendFileSync, mkdirSync, mkdtempSync, readdirSync, rmSync,
  writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { passed_ids } from './wizard-resume.mjs';
import { bold, blue, cyan, dim, green, magenta, red, verdict_keys,
  verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR =
  join(REPO_ROOT, 'tests/fixtures/genre-presets-wizard/results');
export const CHECKLIST_VERSION = 'strdl/genre-presets-wizard/1';

/**
 * One human genre-preset case.
 *
 * @typedef {object} GenreCase
 * @property {string} id - Stable case identifier.
 * @property {string} tier - Complexity tier id.
 * @property {number} step - One-based position inside the tier.
 * @property {number} complexity - Monotonic complexity annotation.
 * @property {string} title - Human-readable case title.
 * @property {string[]} lines - Fixture lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification steps.
 * @property {string} check - Expected result criterion.
 */

/**
 * One tier descriptor.
 *
 * @typedef {object} GenreTier
 * @property {string} id - Tier identifier.
 * @property {string} title - Tier title.
 * @property {string} focus - What the tier exercises.
 */

/**
 * Parsed CLI flags.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Whether to print help.
 * @property {boolean} list - Whether to print the case catalog.
 * @property {boolean} run - Whether to run the interactive wizard.
 * @property {boolean} noLaunch - Whether to skip launching Neovim.
 * @property {boolean} resume - Whether to skip passed cases.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} tier - Tier id filter.
 * @property {string|null} results - Optional result JSONL path.
 */

/**
 * One JSONL verdict record.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} status - Verdict.
 * @property {string} [title] - Case title.
 * @property {string} [tier] - Tier id.
 * @property {string} [note] - Operator note or failure reason.
 */

/** Ordered escalation tiers. */
export const TIERS = /** @type {Array<GenreTier>} */ ([
  { id: 'T1', title: 'offline baselines', focus: 'built-in synths, loudness reference' },
  { id: 'T2', title: 'on-demand GM fonts', focus: 'fetch, silence diagnostics, overrides' },
  { id: 'T3', title: 'genre families', focus: 'orchestral, jazz, funk, cinematic timbre' },
  { id: 'STRESS', title: 'masking and hazards', focus: 'studio bus, register, Wave 2' },
  { id: 'WAVE2', title: 'Wave 2 audition', focus: 'one listening and provenance case per candidate' },
]);

/**
 * Build a self-contained `.strudel` case buffer with comments carrying steps.
 *
 * @param {GenreCase} testCase - Case whose fixture buffer is rendered.
 * @returns {string} Buffer content ending with a newline.
 * @private
 */
function render_case_buffer(testCase) {
  const lines = [
    `// ${CHECKLIST_VERSION} :: ${testCase.id}`,
    `// Title: ${testCase.title}`,
    `// Tier: ${testCase.tier} | Complexity: ${testCase.complexity}`,
    '// Steps:',
    ...testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`),
    `// Check: ${testCase.check}`,
    '// Focused rerun:',
    `//   make genre-presets-wizard ARGS="--only ${testCase.id} --run"`,
    '',
    ...testCase.lines,
    '',
  ];
  return lines.join('\n');
}

/**
 * Case catalog, escalating from offline baselines to dense GM stress.
 *
 * @type {Array<GenreCase>}
 */
export const CASES = /** @type {Array<GenreCase>} */ ([
  {
    id: 'GP001-warm-offline-baseline', tier: 'T1', step: 1, complexity: 1,
    title: 'warm built-in synth baseline is audible and clean offline',
    lines: [
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("triangle")',
      'const bass = n("<0 ~ 4 ~>").scale(SCALE).transpose(-12).sound("sine").gain(0.8)',
      'stack(intro, bass)',
    ],
    steps: [
      'Run :StrdlEnableAudio, then :StrdlEval buffer; confirm sound with sample_maps enabled and disabled',
      'Compare loudness against GP003; warm should be the quietest, least dense reference',
      'Run :StrdlHush after listening',
    ],
    check: 'audible offline with zero GM voices; serves as the clean loudness baseline',
  },
  {
    id: 'GP002-classic-offline-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'classic built-in synth mix keeps the sawtooth chorus controlled',
    lines: [
      'setcpm(120/4)',
      'const SCALE = "c:major"',
      'const lead = n("<0 4 7 6>").scale(SCALE).sound("sawtooth").gain(0.6)',
      'const chords = chord("<C Am F G>").voicing().sound("sine").gain(0.2)',
      'stack(lead, chords)',
    ],
    steps: [
      'Grant consent with :StrdlEnableAudio and evaluate the buffer',
      'Confirm the sawtooth chorus does not dominate the sine chord bed',
      'Run :StrdlHush',
    ],
    check: 'offline-safe moderate brightness with controlled chorus gain',
  },
  {
    id: 'GP003-bright-offline-stress', tier: 'T1', step: 3, complexity: 3,
    title: 'bright square plus sawtooth exposes harmonic overlap',
    lines: [
      'setcpm(124/4)',
      'const SCALE = "c:minor"',
      'const lead = n("<0 4 7 9>").scale(SCALE).sound("square")',
      'const counter = n("<7 6 4 2>").scale(SCALE).sound("square").gain(0.35)',
      'const synth = n("<0 4 7>").scale(SCALE).sound("sawtooth").gain(0.25)',
      'stack(lead, counter, synth)',
    ],
    steps: [
      'Grant consent, evaluate and judge harshness against GP001',
      'Report whether square lead and square counter mask each other',
      'Run :StrdlHush',
    ],
    check: 'offline-safe but spectrally dense; documents the harmonic overlap stress case',
  },
  {
    id: 'GP004-gm-first-note-fetch', tier: 'T2', step: 1, complexity: 4,
    title: 'registered GM voice fetches on first note and stays in :StrdlLogs',
    lines: [
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_piano")',
      'stack(intro)',
    ],
    steps: [
      'With :StrdlEnableAudio granted and runtime.network.sample_maps = true, evaluate',
      'Confirm the first note may arrive slightly later due to on-demand fetch, then settles',
      'Inspect :StrdlLogs for fetch or sound-not-found lines; record network availability',
      'Run :StrdlHush',
    ],
    check: 'gm_piano sounds when the upstream font host is reachable; failures appear as log lines, not eval_error',
  },
  {
    id: 'GP005-sample-maps-off-silence', tier: 'T2', step: 2, complexity: 5,
    title: 'sample_maps=false leaves gm_* silent without an eval_error',
    lines: [
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_piano")',
      'stack(intro)',
    ],
    steps: [
      'Set runtime.network.sample_maps = false (session-only) and grant consent',
      'Evaluate this buffer; confirm no eval_error is raised and :StrdlLogs reports the missing sound',
      'Run :StrdlHush and restore sample_maps = true',
    ],
    check: 'silence plus an explicit log diagnostic; no false eval error or crash',
  },
  {
    id: 'GP006-local-soundfont-precedence', tier: 'T2', step: 3, complexity: 6,
    title: 'local soundfont directory does not override registered GM_FONTS keys',
    lines: [
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_piano")',
      'stack(intro)',
    ],
    steps: [
      'Configure runtime.engine.soundfonts with a local directory and grant consent',
      'Evaluate gm_piano and check whether the local or upstream bank sounds (inspect logs/network)',
      'Document the observed precedence; run :StrdlHush',
    ],
    check: 'record whether registerGmSoundfonts overwrites the local bank; never claim offline override without evidence',
  },
  {
    id: 'GP007-orchestral-family', tier: 'T3', step: 1, complexity: 7,
    title: 'classical_orchestra and baroque_chamber read as acoustic ensembles',
    lines: [
      '// Generate with :StrdlScaffold then pick classical_orchestra, or:',
      'setcpm(88/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_clarinet")',
      'const verse = n("<0 4 7 6>").scale(SCALE).sound("gm_cello")',
      'const chords = chord("<C F G C>").voicing().sound("gm_string_ensemble_1").gain(0.2)',
      'stack(intro, verse, chords)',
    ],
    steps: [
      'Grant consent, evaluate and judge clarinet/cello/string register and blend',
      'Check whether low-mid energy piles up with the bass layer',
      'Run :StrdlHush; optionally compare baroque_chamber (harpsichord/cello/bassoon)',
    ],
    check: 'idiomatic low-middle registers with a balanced ensemble; flag low-mid masking if heard',
  },
  {
    id: 'GP008-jazz-family', tier: 'T3', step: 2, complexity: 8,
    title: 'jazz_combo and big_band_swing keep brass voices distinct',
    lines: [
      'setcpm(116/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 6>").scale(SCALE).sound("gm_tenor_sax").swing(4)',
      'const verse = n("<4 6 7 9>").scale(SCALE).sound("gm_trumpet")',
      'const counter = n("<0 2 4 6>").scale(SCALE).sound("gm_trombone").gain(0.35)',
      'const chords = chord("<Dm7 G7 Cmaj7 Am7>").voicing().sound("gm_electric_piano_1").gain(0.2)',
      'stack(intro, verse, counter, chords)',
    ],
    steps: [
      'Grant consent, evaluate and listen for upper-mid crowding among the three horns',
      'Confirm the trumpet sits in the upper chorus register (degrees 4-9) rather than below F#3',
      'Run :StrdlHush',
    ],
    check: 'brass voices remain distinguishable; flag 500 Hz-4 kHz crowding if heard',
  },
  {
    id: 'GP009-funk-latin-family', tier: 'T3', step: 3, complexity: 9,
    title: 'funk_soul and salsa_mambo balance synth bass against brass',
    lines: [
      'setcpm(112/4)',
      'const SCALE = "c:minor"',
      'const intro = n("<0 3 5 7>").scale(SCALE).sound("gm_electric_piano_1")',
      'const chorus = n("<4 5 7 9>").scale(SCALE).sound("gm_brass_section")',
      'const bass = n("<0 ~ 4 ~>").scale(SCALE).transpose(-12).sound("gm_synth_bass_1").gain(0.8)',
      'stack(intro, chorus, bass)',
    ],
    steps: [
      'Grant consent, evaluate and check bass definition against the brass section',
      'Confirm gm_synth_bass_1 is accepted by the generated bass validator in :StrdlScaffold',
      'Run :StrdlHush',
    ],
    check: 'one clear low anchor and no bass/brass masking; generated bass expression validates',
  },
  {
    id: 'GP010-cinematic-electronic-family', tier: 'T3', step: 4, complexity: 10,
    title: 'cinematic_epic and synthwave_electro contrast acoustic and raw synth leads',
    lines: [
      'setcpm(88/4)',
      'const SCALE = "c:minor"',
      'const intro = n("<0 0 4 2>").scale(SCALE).sound("gm_cello")',
      'const chorus = n("<4 5 7 9>").scale(SCALE).sound("gm_brass_section").gain(0.6)',
      'const chords = chord("<Cm Ab Eb Bb>").voicing().sound("gm_string_ensemble_1").gain(0.2)',
      'stack(intro, chorus, chords)',
    ],
    steps: [
      'Grant consent, evaluate and judge dynamic arc from cello to brass chorus',
      'Compare against a synthwave_electro scaffold (square/sawtooth) for headroom',
      'Run :StrdlHush',
    ],
    check: 'register arc is audible without clipping; raw oscillator brightness stays controlled',
  },
  {
    id: 'GP011-dense-gm-studio-headroom', tier: 'STRESS', step: 1, complexity: 11,
    title: 'dense GM preset through the studio bus keeps peak under -1 dBFS',
    lines: [
      '// Generate funk_soul with mixer = "studio" via :StrdlScaffold, then:',
      '// Compare :StrdlMixer off vs studio with :StrdlEnableAudio consent.',
      '// Measure peak/RMS/LUFS/clipped samples in the opt-in real-engine probe.',
      'setcpm(112/4)',
      'const SCALE = "c:minor"',
      'const lead = n("<0 3 5 7>").scale(SCALE).sound("gm_electric_piano_1")',
      'const counter = n("<0 2 4 6>").scale(SCALE).sound("gm_tenor_sax").gain(0.35)',
      'const bass = n("<0 ~ 4 ~>").scale(SCALE).transpose(-12).sound("gm_synth_bass_1").gain(0.8)',
      'const chords = chord("<Cm7 Abmaj7 Ebmaj7 Bb7>").voicing().sound("gm_electric_piano_1").gain(0.2)',
      'stack(lead, counter, bass, chords)',
    ],
    steps: [
      'Grant consent, evaluate with mixer = "off" and note loudness and clipping',
      'Apply :StrdlMixer studio and re-evaluate; check for masking, bus-tail smear and clipped samples',
      'If peak exceeds -1 dBFS or clipped samples > 0, reduce sends first (keep sum <= 1), then layer gains',
      'Run :StrdlHush',
    ],
    check: 'no clipping and no unmanageable masking; any mix adjustment is recorded as an operator note',
  },
  {
    id: 'GP012-register-hazard-transpose', tier: 'STRESS', step: 2, complexity: 12,
    title: 'low-register GM leads need hand transpose to stay idiomatic',
    lines: [
      '// romantic_salon verse gm_violin / folk_celtic verse gm_flute:',
      '// hand .transpose(12) on the verseVoice line, or raise SCALE root octave.',
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_piano")',
      'const verse = n("<0 2 4 6>").scale(SCALE).transpose(12).sound("gm_violin")',
      'stack(intro, verse)',
    ],
    steps: [
      'Grant consent and evaluate the untransposed violin/flute first; note thin or pitch-shifted tone',
      'Add .transpose(12) on the verseVoice line and re-evaluate',
      'Check :StrdlLogs for fontPitch out-of-zone errors; run :StrdlHush',
    ],
    check: 'transpose restores idiomatic register; no out-of-zone throw is silently swallowed',
  },
  {
    id: 'GP013-wave2-candidate-probe', tier: 'STRESS', step: 3, complexity: 13,
    title: 'Wave 2 GM candidates pass the opt-in HTTP and zone probe',
    lines: [
      '// Run: STRDL_REAL_GM_FONTS=1 make real-gm-fonts -- --out /tmp/opencode/gm-probe.json',
      '// Advisory candidates: gm_electric_bass_finger, gm_drawbar_organ,',
      '// gm_overdriven_guitar, gm_alto_sax, gm_vibraphone, gm_clavinet,',
      '// gm_pad_warm, gm_choir_aahs, gm_acoustic_guitar_steel, gm_tuba.',
      '// No Wave 2 name is registered until HTTP, zone and listening checks pass.',
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_piano")',
      'stack(intro)',
    ],
    steps: [
      'Run the opt-in real-gm-fonts probe and inspect the advisory wave2_usable count',
      'Confirm no Wave 2 name appears in GM_FONTS or gm-voices.json before verification',
      'Record which candidate banks cover C2-E4 and F3-A4 and whether any warrant registration',
    ],
    check: 'provenance, HTTP status and zone coverage are recorded before any Wave 2 registration',
  },
  {
    id: 'GP014-wave2-audition-gate', tier: 'STRESS', step: 4, complexity: 14,
    title: 'Wave 2 candidates sound only under explicit audition opt-in',
    lines: [
      '// Audition command (opt-in env, this session only):',
      '//   STRDL_WAVE2_AUDITION=1 make genre-presets-wizard ARGS="--only GP014-wave2-audition-gate --run"',
      '// Candidate bank verified by make real-gm-fonts: 0160_JCLive_sf2_file.',
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      'const intro = n("<0 2 4 2>").scale(SCALE).sound("gm_drawbar_organ")',
      'stack(intro)',
    ],
    steps: [
      'Evaluate this buffer without STRDL_WAVE2_AUDITION and confirm gm_drawbar_organ is silent without an eval_error',
      'Relaunch the wizard with STRDL_WAVE2_AUDITION=1, grant consent and evaluate; confirm the organ sounds',
      'Judge timbre and note which of the ten ranked candidates deserve GM_FONTS promotion',
      'Run :StrdlHush; record verdicts and any provenance concerns as operator notes',
    ],
    check: 'candidates stay silent under shipped defaults and sound only under explicit audition opt-in',
  },
  ...[
    ['gm_electric_bass_finger', '0330_JCLive_sf2_file', 'fingerstyle electric bass for funk, rock and fusion'],
    ['gm_drawbar_organ', '0160_JCLive_sf2_file', 'Hammond-style organ for gospel, organ trio and dub'],
    ['gm_overdriven_guitar', '0290_JCLive_sf2_file', 'driven electric guitar for rock, blues and metal'],
    ['gm_alto_sax', '0650_JCLive_sf2_file', 'alto reed for big band, jazz and funk horns'],
    ['gm_vibraphone', '0110_JCLive_sf2_file', 'mallet chords for cool jazz, bossa and film'],
    ['gm_clavinet', '0070_JCLive_sf2_file', 'clavinet for funk, soul and dub keyboards'],
    ['gm_pad_warm', '0890_JCLive_sf2_file', 'warm analog pad for ambient, cinematic and synthwave'],
    ['gm_choir_aahs', '0520_JCLive_sf2_file', 'choir timbre for cinematic, choral and gospel'],
    ['gm_acoustic_guitar_steel', '0250_JCLive_sf2_file', 'steel-string guitar for folk, country and pop'],
    ['gm_tuba', '0580_JCLive_sf2_file', 'tuba foundation for brass band and orchestral'],
  ].map(([name, bank, purpose], index) => ({
    id: `GP0${15 + index}-wave2-${name.replace(/^gm_/, '')}`,
    tier: 'WAVE2',
    step: index + 1,
    complexity: 15 + index,
    title: `${name} audition for ${purpose}`,
    lines: [
      '// Audition command (opt-in env, this session only):',
      '//   STRDL_WAVE2_AUDITION=1 make genre-presets-wizard',
      `//       ARGS="--only GP0${15 + index}-wave2-${name.replace(/^gm_/, '')} --run"`,
      `// Candidate bank verified by make real-gm-fonts: ${bank}.`,
      'setcpm(96/4)',
      'const SCALE = "c:major"',
      `const intro = n("<0 2 4 2>").scale(SCALE).sound("${name}")`,
      'stack(intro)',
    ],
    steps: [
      `Evaluate without STRDL_WAVE2_AUDITION and confirm ${name} is silent without an eval_error`,
      `Relaunch with STRDL_WAVE2_AUDITION=1, grant consent and evaluate; confirm ${name} sounds`,
      `Judge register, tone and genre fit for ${purpose}; check :StrdlLogs for sound-not-found lines`,
      'Record a pass only if both silence under defaults and audible opt-in pass; note provenance concerns',
      'Run :StrdlHush after listening',
    ],
    check: `${name} stays silent under shipped defaults, sounds under audition opt-in `
      + 'and has a recorded human timbre and provenance verdict',
  })),
]);

/**
 * Parse CLI flags; unknown options fail loudly.
 *
 * @param {string[]} argv - Arguments excluding the Node executable and script.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown flag or missing value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, results: null,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    switch (arg) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[i + 1] ?? null; i += 1; break;
      case '--tier': options.tier = argv[i + 1] ?? null; i += 1; break;
      case '--results': options.results = argv[i + 1] ?? null; i += 1; break;
      default: throw new Error(`unknown option: ${arg}`);
    }
  }
  if (['--only', '--tier', '--results']
    .some((flag) => { const at = argv.indexOf(flag); return at !== -1 && !argv[at + 1]; })) {
    throw new Error('flag requires a value');
  }
  return options;
}

/**
 * Return existing timestamped result JSONL files.
 *
 * @returns {string[]} Absolute paths sorted by name.
 * @private
 */
function result_files() {
  try {
    return readdirSync(RESULTS_DIR)
      .filter((name) => name.endsWith('.jsonl'))
      .sort()
      .map((name) => join(RESULTS_DIR, name));
  } catch {
    return [];
  }
}

/**
 * Select cases matching filters and resume state.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} passed - Case ids already passed.
 * @returns {Array<GenreCase>} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 * @private
 */
function select_cases(options, passed) {
  const cases = CASES.filter((testCase) => {
    if (options.tier && testCase.tier !== options.tier) return false;
    if (options.only && !testCase.id.includes(options.only)) return false;
    if (options.resume && passed.has(testCase.id)) return false;
    return true;
  });
  if (cases.length === 0) throw new Error('no cases match the given filters');
  return cases;
}

/**
 * Append one JSONL verdict line.
 *
 * @param {string} file - Result log path.
 * @param {ResultRecord} record - Verdict record to append.
 * @returns {void} Nothing; appends to disk.
 * @private
 */
function append_result(file, record) {
  appendFileSync(file, `${JSON.stringify({
    version: CHECKLIST_VERSION,
    time: new Date().toISOString(),
    ...record,
  })}\n`, 'utf8');
}

/**
 * Print case details before and after launching Neovim.
 *
 * @param {GenreCase} testCase - Case to print.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Total selected cases.
 * @returns {void} Nothing; writes to stdout.
 * @private
 */
function print_case(testCase, index, total) {
  process.stdout.write(`\n${bold(`[${index + 1}/${total}] ${testCase.id}`)} ${cyan(testCase.title)}\n`);
  process.stdout.write(`${dim('Tier:')} ${testCase.tier}  ${dim('Complexity:')} ${testCase.complexity}\n`);
  testCase.steps.forEach((step, stepIndex) => {
    process.stdout.write(`  ${stepIndex + 1}. ${step}\n`);
  });
  process.stdout.write(`${green('Check:')} ${testCase.check}\n`);
  process.stdout.write(`${dim('Rerun:')} make genre-presets-wizard ARGS="--only ${testCase.id} --run"\n`);
}

/**
 * Print help text.
 *
 * @returns {string} Usage text.
 * @private
 */
function usage() {
  return [
    'Genre preset and GM soundfont human walk.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1, T2, T3, STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/GENRE_PRESETS_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {GenreCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const result = spawnSync('sh', [join(REPO_ROOT, 'scripts/visual-session.sh')], {
    env: {
      ...process.env,
      STRDL_VISUAL_CASE: testCase.id,
      STRDL_VISUAL_FILE: file,
    },
    stdio: 'inherit',
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print pass/fail/skip/note totals and the results path.
 *
 * @param {Record<string, number>} totals - Response counts.
 * @param {string[]} failures - Case ids that failed, in walk order.
 * @param {string} resultsFile - Path where results were saved.
 * @returns {void} Nothing; writes to stdout.
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive genre-preset walk.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or filters match nothing.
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
  const prompt = (await import('node:readline/promises')).createInterface({
    input: process.stdin, output: process.stdout,
  });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-genre-presets-wizard-'));
  process.stdout.write(`${blue('Genre preset walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from offline baselines to dense GM stress.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/GENRE_PRESETS_MANUAL.md\n\n');
  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch or reprint the current case after a verdict.
       *
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or repeats details.
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) print_case(testCase, index, cases.length);
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the wizard\n`);
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);
      /** @type {string|null} */
      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') { relaunch_case(); continue; }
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
        if (Object.hasOwn(responses, answer)) { status = responses[answer]; continue; }
        process.stdout.write(verdict_keys());
      }
      const note = status === 'pass' ? ''
        : (await prompt.question(dim('  reason (optional): '))).trim();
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
 * @param {string[]} argv - Arguments after the script name.
 * @returns {Promise<void>} Resolves after handling the requested mode.
 */
export async function main(argv = process.argv.slice(2)) {
  const options = parse_args(argv);
  if (options.help || (!options.run && !options.list)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const tier of TIERS) {
      process.stdout.write(`\n${bold(tier.id)} — ${tier.title} (${tier.focus})\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id}  ${testCase.title}\n`);
      }
    }
    return;
  }
  await wizard(options);
}

if (process.argv[1]
  && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  await main();
}
