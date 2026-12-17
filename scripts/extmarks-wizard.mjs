#!/usr/bin/env node
/**
 * Progressive, human-executed checks for current-note source extmarks.
 *
 * Drives a tiered walk (T1 through T5, then STRESS) over Strudel mini notation
 * placed directly in calls and in variables. Each case writes a generated
 * `.strudel` buffer, opens it in Neovim, prints numbered checks, and records the
 * operator's pass/fail/skip/note response in a local JSONL log. A generated
 * `:StrdlExtmarkProbe` command prints the exact extmark rows, columns and token
 * text so the human verdict is auditable. Opt-in only: never called by
 * tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/extmarks-wizard
 * @see docs/EXTMARKS_MANUAL.md
 */
// Progressive, human-executed current-note extmark checks. Tiers escalate from
// single mini-notation tokens in calls to variables, lifecycle and stress.
// Opt-in only: never part of tests/run.sh, make check, make verify, or CI.
// See docs/EXTMARKS_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/**
 * Paths and protocol tag for this walk.
 *
 * REPO_ROOT is the repository root, RESULTS_DIR is the JSONL log directory,
 * and CHECKLIST_VERSION is stamped into every appended result record.
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Directory holding this walk's JSONL result logs under `tests/fixtures`.
 */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/extmarks-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/extmarks-wizard/1';

/**
 * Parsed CLI options for the parity walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} tier - Tier id filter.
 * @property {boolean} stress - Shorthand for the STRESS tier.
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
 * Shape of a tier descriptor in TIERS.
 *
 * @typedef {object} ExtmarkTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/**
 * Ordered escalation tiers for the extmark walk.
 *
 * Frozen so the walk order stays stable. T4 moves mini notation into variables,
 * T5 covers lifecycle, and STRESS runs last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'direct single tokens', focus: 'one mini-notation form per call' },
  { id: 'T2', title: 'direct combinations', focus: 'nested, repeated and numeric forms' },
  { id: 'T3', title: 'calls with chains', focus: 'colour, gain, sample and chord traps' },
  { id: 'T4', title: 'variables', focus: 'marks land in the defining string, not the call' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, scroll, insertion and visual toggle' },
  { id: 'STRESS', title: 'stress', focus: 'dense tokens, repeat counts, duplicate lines' },
]);

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
/**
 * Shape of one extmark case.
 *
 * @typedef {object} ExtmarkCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T5 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} expected - Token texts a mark may legitimately cover.
 * @property {string[]} forbidden - Token texts that must never be marked.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Frozen extmark case catalog.
 *
 * Authored cases progress from a single plain token through combined mini
 * notation, chained-method location traps, variables, lifecycle and stress.
 * Complexity increases strictly so the human walk escalates.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ExtmarkCase>} ExtmarkCaseList
 */
export const CASES = Object.freeze([
  {
    id: 'E001-plain', tier: 'T1', step: 1, complexity: 1,
    title: 'plain notes directly in note()',
    lines: ['note("c4 e4 g4 b4")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['note'],
    steps: [
      'Run :StrdlEval, wait one cycle, then run :StrdlExtmarkProbe four times',
      'Confirm each mark covers exactly one of c4, e4, g4, b4, never the whole quoted string',
      'Confirm the buffer text is unchanged and no mark sits on the word note',
    ],
    check: 'one token per mark, exact columns, no whole-string snapping',
  },
  {
    id: 'E002-bracket-chord', tier: 'T1', step: 2, complexity: 2,
    title: 'bracket chord in note()',
    lines: ['note("[c4 e4 g4]")'],
    expected: ['c4', 'e4', 'g4'], forbidden: ['[', ']'],
    steps: [
      'Evaluate and probe several times through the cycle',
      'Confirm simultaneous notes are marked on their own note tokens',
      'Confirm the brackets themselves carry no mark',
    ],
    check: 'chord voices mark individually, brackets stay clean',
  },
  {
    id: 'E003-angle-alternation', tier: 'T1', step: 3, complexity: 3,
    title: 'angle alternation in note()',
    lines: ['note("<c4 e4 g4 b4>")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['<', '>'],
    steps: [
      'Evaluate and probe across two full cycles',
      'Confirm the mark moves to the next alternation token each cycle',
      'Confirm the angle brackets carry no mark',
    ],
    check: 'the sounding alternate is marked, not the enclosing brackets',
  },
  {
    id: 'E004-repeat-count', tier: 'T1', step: 4, complexity: 4,
    title: 'repeat count must never be marked',
    lines: ['note("c4*2 e4*2")'],
    expected: ['c4', 'e4'], forbidden: ['2', '*'],
    steps: [
      'Evaluate and probe several times',
      'Confirm marks cover c4 and e4 only',
      'Confirm the width-one repeat counts 2 are never highlighted',
    ],
    check: 'the note token wins over a narrower repeat-count range',
  },
  {
    id: 'E005-rest', tier: 'T1', step: 5, complexity: 5,
    title: 'rest is skipped',
    lines: ['note("c4 ~ e4 ~")'],
    expected: ['c4', 'e4'], forbidden: ['~'],
    steps: [
      'Evaluate and probe through the cycle',
      'Confirm only c4 and e4 are ever marked',
      'Confirm no mark lands on the two ~ rests',
    ],
    check: 'rests produce no active hap and no extmark',
  },

  {
    id: 'E010-grouped-repeat', tier: 'T2', step: 1, complexity: 6,
    title: 'repeated bracket group',
    lines: ['note("[c4 e4]*2 [g4 b4]*2")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['2'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm each repeat lights one note in its group',
      'Confirm neither repeat count 2 is marked',
    ],
    check: 'a repeated group marks its notes, not the group count',
  },
  {
    id: 'E011-nested-brackets', tier: 'T2', step: 2, complexity: 7,
    title: 'nested bracket groups',
    lines: ['note("[[c4 e4] [g4 b4]]")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['['],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks land on the innermost note tokens',
      'Confirm no bracket character is marked',
    ],
    check: 'nesting resolves to leaf note tokens',
  },
  {
    id: 'E012-alternating-groups', tier: 'T2', step: 3, complexity: 8,
    title: 'alternation of bracket groups',
    lines: ['note("<[c4 e4] [g4 b4]>")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['<'],
    steps: [
      'Evaluate and probe across two cycles',
      'Confirm the mark alternates between the two chord voices',
      'Confirm no enclosing bracket or angle is marked',
    ],
    check: 'angle alternation and bracket chords compose correctly',
  },
  {
    id: 'E013-subdivision', tier: 'T2', step: 4, complexity: 9,
    title: 'subdivision counts are not notes',
    lines: ['note("c4/2 e4/3 g4")'],
    expected: ['c4', 'e4', 'g4'], forbidden: ['2', '3'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm the marks cover c4, e4 and g4',
      'Confirm the subdivision counts after / are never highlighted',
    ],
    check: 'subdivision divisors stay unmarked while notes light up',
  },
  {
    id: 'E014-numeric', tier: 'T2', step: 5, complexity: 10,
    title: 'numeric mini notation with repeat',
    lines: ['note("<0 2 1 3>*4")'],
    expected: ['0', '2', '1', '3'], forbidden: ['4'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm single digits 0, 2, 1, 3 are marked as notes',
      'Confirm the repeat count 4 is never marked',
    ],
    check: 'numeric notes are resolved from the note token, not the count',
  },

  {
    id: 'E020-sample-names', tier: 'T3', step: 1, complexity: 11,
    title: 'sample names directly in s()',
    lines: ['s("bd hh sd hh")'],
    expected: ['bd', 'hh', 'sd'], forbidden: ['s'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks cover the sounding sample name token',
      'Confirm nothing lands on the function name or quotes',
    ],
    check: 'sample-name haps resolve to their exact mini-notation token',
  },
  {
    id: 'E021-chord-symbols', tier: 'T3', step: 2, complexity: 12,
    title: 'chord symbols voiced from a string pattern',
    lines: ['"<Cmaj7 Am7 Dm7 G7>".voicing().s("sawtooth")'],
    expected: ['Cmaj7', 'Am7', 'Dm7', 'G7'], forbidden: ['<'],
    steps: [
      'Evaluate and probe across two cycles',
      'Confirm four distinct voiced chords are audible',
      'Confirm each sounding chord symbol is marked as one token',
      'Confirm angle brackets and spaces carry no mark',
    ],
    check: 'multi-character chord symbols light up whole and voice audibly',
  },
  {
    id: 'E022-colour-chain', tier: 'T3', step: 3, complexity: 13,
    title: 'colour argument must not mask the note',
    lines: ['note("c4 e4 g4").color("#ff0000")'],
    expected: ['c4', 'e4', 'g4'], forbidden: ['ff0000'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks cover note tokens, not the colour argument',
      'Confirm the filled background uses the red note colour',
    ],
    check: 'a chained colour location never wins over the mini-notation leaf',
  },
  {
    id: 'E023-gain-repeat-chain', tier: 'T3', step: 4, complexity: 14,
    title: 'gain chain with numeric repeat',
    lines: ['note("<0 2 1 3>*4").gain(0.02)'],
    expected: ['0', '2', '1', '3'], forbidden: ['4', '0.02'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm marks cover the four numeric notes only',
      'Confirm neither the repeat count 4 nor 0.02 is highlighted',
    ],
    check: 'chained gain and repeat counts never replace the note token',
  },
  {
    id: 'E024-sample-override-chain', tier: 'T3', step: 5, complexity: 15,
    title: 'sample override must not mask the note',
    lines: ['note("c4 e4").s("saw")'],
    expected: ['c4', 'e4'], forbidden: ['saw'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks stay on c4 and e4',
      'Confirm the sample name saw is never highlighted',
    ],
    check: 'the note token wins over a trailing .s() sample location',
  },
  {
    id: 'E025-comma-stack', tier: 'T3', step: 6, complexity: 16,
    title: 'comma-separated mini-notation layers',
    lines: ['note("c4 e4, g4 b4")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: [','],
    steps: [
      'Evaluate and probe through the cycle',
      'Confirm notes from both comma-separated layers are marked',
      'Confirm the comma itself carries no mark',
    ],
    check: 'mini-notation stacks mark notes from every layer',
  },

  {
    id: 'E030-string-variable', tier: 'T4', step: 1, complexity: 17,
    title: 'mini-notation string in a variable',
    lines: ['const p = "c4 e4 g4";', 'note(p)'],
    expected: ['c4', 'e4', 'g4'], forbidden: ['p'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks land inside the string on the definition line',
      'Confirm the variable name p on the call line is never marked',
    ],
    check: 'the mark points at the defining mini notation, not the call site',
  },
  {
    id: 'E031-pattern-variable', tier: 'T4', step: 2, complexity: 18,
    title: 'pattern variable in stack',
    lines: ['const pat = note("<c4 e4 g4 b4>");', 'stack(pat)'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['pat'],
    steps: [
      'Evaluate and probe across two cycles',
      'Confirm each alternate is marked on the definition line',
      'Confirm the stack(pat) line carries no mark',
    ],
    check: 'pattern variables keep exact source rows and columns',
  },
  {
    id: 'E032-two-variables', tier: 'T4', step: 3, complexity: 19,
    title: 'two variables stacked on one line',
    lines: [
      'const a = "c4 e4";',
      'const b = "g4 b4";',
      'stack(note(a), note(b))',
    ],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['stack'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm marks appear on both definition lines',
      'Confirm no mark lands on the stack call or variable names',
    ],
    check: 'each variable owns its own source range',
  },
  {
    id: 'E033-fragment-definitions', tier: 'T4', step: 4, complexity: 20,
    title: 'fragment definition line offset',
    lines: ['const notes = "<0 2 1 3>*4";', 'stack(note(notes))'],
    expected: ['0', '2', '1', '3'], forbidden: ['4'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm marks sit on the digits of the first line, not the fragment row',
      'Confirm the repeat count 4 is never marked',
    ],
    check: 'prepended definitions keep their original buffer row',
  },
  {
    id: 'E034-variable-chain', tier: 'T4', step: 5, complexity: 21,
    title: 'chord variable with voicing and gain chain',
    lines: ['const chords = "<Cmaj7 Am7>";', 'chords.voicing().s("sawtooth").gain(0.4)'],
    expected: ['Cmaj7', 'Am7'], forbidden: ['0.4'],
    steps: [
      'Evaluate and probe across two cycles',
      'Confirm two distinct voiced chords are audible',
      'Confirm the sounding chord symbol is marked in the definition',
      'Confirm the gain argument is never highlighted',
    ],
    check: 'variable chord symbols survive a voicing, sound and gain chain',
  },
  {
    id: 'E035-drum-variable', tier: 'T4', step: 6, complexity: 22,
    title: 'drum pattern variable with repeat',
    lines: ['const drums = "bd [hh sd]*2";', 's(drums)'],
    expected: ['bd', 'hh', 'sd'], forbidden: ['2'],
    steps: [
      'Evaluate and probe repeatedly',
      'Confirm sample names inside the variable are marked',
      'Confirm the repeat count 2 is never marked',
    ],
    check: 'nested sample groups in a variable resolve leaf tokens',
  },

  {
    id: 'E040-re-eval', tier: 'T5', step: 1, complexity: 23,
    title: 'editing and re-evaluating moves marks',
    lines: ['note("c4 e4 g4 b4")', '// edit g4 to e5, then run :StrdlEval again'],
    expected: ['c4', 'e4', 'g4', 'b4', 'e5'], forbidden: ['note'],
    steps: [
      'Evaluate, probe, then change g4 to e5 and run :StrdlEval again',
      'Probe repeatedly and confirm only the edited token now lights as e5',
      'Confirm no stale mark remains on the old g4 columns',
    ],
    check: 'latest evaluation replaces earlier source ranges in place',
  },
  {
    id: 'E041-scroll', tier: 'T5', step: 2, complexity: 24,
    title: 'marks follow their source line while scrolling',
    lines: [
      '// padding above',
      '// padding above',
      'note("<c4 e4 g4 b4>")',
      '// padding below',
      '// padding below',
    ],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['padding'],
    steps: [
      'Evaluate and confirm no mark sits on either padding comment',
      'Insert a comment line directly above the pattern line, then scroll up and down',
      'Run :StrdlExtmarkProbe and confirm the marks report the pattern on its new row, not the inserted comment',
    ],
    check: 'insertions inside evaluated code and scrolling keep marks on the pattern row',
  },
  {
    id: 'E042-insert-line', tier: 'T5', step: 3, complexity: 25,
    title: 'inserting a line above tracks the pattern',
    lines: ['note("c4 e4 g4")', '// insertion target'],
    expected: ['c4', 'e4', 'g4'], forbidden: ['target'],
    steps: [
      'Evaluate, then use O on the second line to insert a new comment above the pattern',
      'Run :StrdlExtmarkProbe and confirm the pattern marks now report row 2',
      'Confirm the inserted comment carries no mark',
    ],
    check: 'source marks move with their line after an insertion',
  },
  {
    id: 'E043-visual-toggle', tier: 'T5', step: 4, complexity: 26,
    title: 'visual gate clears and restores marks',
    lines: ['note("c4 e4 g4 b4")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['note'],
    steps: [
      'Evaluate, confirm marks, then run :StrdlVisual off and probe again',
      'Confirm zero source-highlight extmarks while visuals are off',
      'Run :StrdlVisual on, re-evaluate, and confirm exactly one token mark returns',
    ],
    check: 'the visual gate clears and restores source decorations without duplication',
  },

  {
    id: 'E050-dense-line', tier: 'STRESS', step: 1, complexity: 27,
    title: 'sixteen notes on one line',
    lines: ['note("c4 d4 e4 f4 g4 a4 b4 c5 d5 e5 f5 g5 a5 b5 c6")'],
    expected: ['c4', 'd4', 'e4', 'f4', 'g4', 'a4', 'b4', 'c5', 'd5', 'e5', 'f5', 'g5', 'a5', 'b5', 'c6'],
    forbidden: ['note'],
    steps: [
      'Evaluate and probe repeatedly through the cycle',
      'Confirm every mark covers one note token and none covers a space or quote',
      'Confirm the probe count stays bounded and no evaluation error appears',
    ],
    check: 'dense mini notation stays token-exact and bounded',
  },
  {
    id: 'E051-many-variables', tier: 'STRESS', step: 2, complexity: 28,
    title: 'four variables across multiple lines',
    lines: [
      'const low = "c4 e4";',
      'const high = "g4 b4";',
      'const drums = "bd [hh sd]*2";',
      'const chords = "<Cmaj7 Am7>";',
      'stack(note(low), note(high), s(drums), note(chords))',
    ],
    expected: ['c4', 'e4', 'g4', 'b4', 'bd', 'hh', 'sd', 'Cmaj7', 'Am7'],
    forbidden: ['2', 'stack'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm marks report the correct definition row for every variable',
      'Confirm repeat count 2 and the stack line are never marked',
    ],
    check: 'the generated stack program maps back to four distinct source rows',
  },
  {
    id: 'E052-repeat-overload', tier: 'STRESS', step: 3, complexity: 29,
    title: 'repeat counts never win over notes',
    lines: ['note("c4*3 e4*3 [g4 b4]*2")'],
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: ['3', '2'],
    steps: [
      'Evaluate and probe repeatedly through two cycles',
      'Confirm c4, e4, g4 and b4 all get highlighted over the cycle',
      'Confirm the narrow repeat counts 3 and 2 are never highlighted',
    ],
    check: 'narrow count ranges cannot mask a sounding note, all four notes stay visible',
  },
  {
    id: 'E053-unicode-duplicate', tier: 'STRESS', step: 4, complexity: 30,
    title: 'duplicate lines after a non-ASCII comment',
    lines: [
      '// note — first line',
      'note("c4 e4 g4")',
      '// note — second line',
      'note("c4 e4 g4")',
    ],
    expected: ['c4', 'e4', 'g4'], forbidden: ['note', '—'],
    steps: [
      'Evaluate and probe through two cycles',
      'Confirm marks report both pattern rows 2 and 4, not only the first',
      'Confirm the em dash comment does not shift marks into earlier columns',
    ],
    check: 'non-ASCII text and duplicate lines keep exact rows and columns',
  },
]);

/**
 * Render a case into a `.strudel` buffer for manual extmark checks.
 *
 * Combines the case's Strudel lines with @strdl metadata, tier and complexity
 * annotations, expected and forbidden tokens, numbered manual steps, and
 * repeatable commands including a focused `--only` rerun. Pure: returns text
 * without writing files.
 *
 * @param {ExtmarkCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see ExtmarkCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {ExtmarkTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Extmark ${testCase.id}`,
    '// @strdl tags: test, extmarks, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    `// Expected mark tokens: ${testCase.expected.join(', ')}`,
    `// Must never mark: ${testCase.forbidden.length > 0 ? testCase.forbidden.join(', ') : 'none'}`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/EXTMARKS_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval          re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlExtmarkProbe  print current extmarks as row, columns, token, group',
    '//   :StrdlVisual off    clear source decorations',
    '//   :StrdlVisual on     restore source decorations, then re-evaluate',
    '//   :checkhealth strdl  inspect runtime and visual state',
    '//   :q                  return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/extmarks-wizard.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',
  ].join('\n');
}

/**
 * Build the Lua probe script injected into the wizard's Neovim session.
 *
 * Defines `:StrdlExtmarkProbe`, which prints each current source-highlight
 * extmark as a 1-based row, 0-based column span, the exact covered token text
 * and its highlight group. Pure: returns Lua source without writing files.
 *
 * @returns {string} Lua source for the generated probe file.
 */
export function render_probe_script() {
  return [
    '-- Generated by scripts/extmarks-wizard.mjs. Do not commit.',
    'local decorations = require("strdl.editor.decorations")',
    'local highlight = require("strdl.visual.source_highlight")',
    'pcall(vim.api.nvim_del_user_command, "StrdlExtmarkProbe")',
    'vim.api.nvim_create_user_command("StrdlExtmarkProbe", function()',
    '  local bufnr = vim.api.nvim_get_current_buf()',
    '  local ns = decorations.namespace(highlight.PROVIDER)',
    '  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })',
    '  if #marks == 0 then',
    '    print("[extmark probe] no source-highlight extmarks in this buffer")',
    '    return',
    '  end',
    '  local parts = {}',
    '  for _, mark in ipairs(marks) do',
    '    local row, col, info = mark[2], mark[3], mark[4]',
    '    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ""',
    '    local token = line:sub(col + 1, info.end_col or col)',
    '    parts[#parts + 1] = string.format("L%d c%d..%d %q %s", row + 1, col,',
    '      info.end_col or col, token, info.hl_group or "")',
    '  end',
    '  print("[extmark probe] " .. #marks .. " marks: " .. table.concat(parts, ", "))',
    'end, {})',
    'print("[extmark probe] :StrdlExtmarkProbe lists row, columns, token and group")',
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, expected tokens, steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because Neovim's
 * alternate screen can erase the first print.
 *
 * @param {ExtmarkCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {ExtmarkTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  process.stdout.write(`  ${green('EXPECT:')} ${testCase.expected.join(', ')}\n`);
  process.stdout.write(`  ${red('NEVER:')} ${testCase.forbidden.join(', ')}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * Recognises -h/--help, --list, --run, --no-launch, --resume, --stress,
 * --only, --tier and --results. Value-taking flags consume the next argv
 * element; an unknown flag or a missing value throws.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Options with boolean flags and nullable string values.
 * @throws {Error} On an unknown option or a missing --only/--tier/--results value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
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
 * Build the CLI help text.
 *
 * Lists every supported flag, the interactive response keys and the manual
 * procedure document. Pure: returns a string without writing to stdout.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/extmarks-wizard.mjs [options]',
    '',
    'Progressive, human-executed current-note extmark checks. Tiers T1..T5 add',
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
    'In Neovim, :StrdlExtmarkProbe prints each current mark as row, columns,',
    'token text and highlight group. Audio consent is not required for marks.',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/EXTMARKS_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * Spawns `sh scripts/visual-session.sh` with the case file in STRDL_VISUAL_FILE
 * and the generated probe path in STRDL_EXTMARKS_PROBE. The extra `-c` argument
 * loads the probe file through `dofile` so path quoting stays simple.
 *
 * @param {ExtmarkCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @param {string} probe - Absolute path of the generated Lua probe file.
 * @returns {string|null} Problem description on spawn failure or non-zero exit,
 *   otherwise null.
 * @private
 */
function launch_neovim(testCase, file, probe) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
    STRDL_EXTMARKS_PROBE: probe,
  };
  const args = [script, '-c', 'lua dofile(os.getenv("STRDL_EXTMARKS_PROBE"))'];
  const result = spawnSync('sh', args, { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * Reads RESULTS_DIR but does not create it; returns an empty array when it is
 * absent. Only files ending in `.jsonl` are returned, as absolute paths.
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
 * Creates the parent directory when needed and writes a single line containing
 * the checklist version, an ISO timestamp, and the caller's fields spread last
 * so they take precedence over the defaults.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id`, `status` and `note`.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select the cases the wizard should walk.
 *
 * --only filters by case-id substring and throws when nothing matches;
 * otherwise --tier/--stress filters by tier; otherwise, when --resume is set,
 * ids already recorded as pass are removed. Only one filter branch applies.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {ExtmarkCaseList} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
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
 * Run the interactive extmark walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the most
 * recent log for passed ids, writes each case buffer and the probe script into
 * a fresh temp directory, launches Neovim unless --no-launch, and prompts for
 * pass/fail/skip/note/relaunch/quit. Every response is appended to the JSONL
 * log; the readline interface and temp directory are closed in a finally block.
 * Quitting early returns the summary for responses recorded so far.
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
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-extmarks-wizard-'));
  const probe = join(work_dir, 'extmark-probe.lua');
  writeFileSync(probe, render_probe_script());

  process.stdout.write(`${blue('Extmark walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from one token in a call to variables and stress. Do not skip ahead.\n');
  process.stdout.write(':StrdlExtmarkProbe prints exact rows, columns and tokens; marks need no audio grant.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/EXTMARKS_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch the current case after a verdict.
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or records a skip.
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file, probe);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the extmarks\n`);
        // Neovim's alternate screen can erase the pre-launch print.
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
 * Prints help for --help or when no action flag is given, prints the tiered
 * case list for --list, and otherwise awaits the interactive wizard so callers
 * can catch rejected promises.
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
 * True when this module is executed as `node scripts/extmarks-wizard.mjs`.
 *
 * Guards the side-effecting main() call so tests can import the exported
 * helpers without starting an interactive wizard.
 */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
