#!/usr/bin/env node
/**
 * ANSI colour helpers shared by human-facing Node scripts: the opt-in
 * interactive wizards, the documentation check and the reference generator.
 *
 * Colour is enabled only when stdout is a TTY, unless `FORCE_COLOR` is set.
 * `NO_COLOR` and `STRDL_NO_COLOR` always disable it. Helpers wrap whole
 * strings, so case catalogs, generated buffers, generated Lua and JSONL
 * records stay plain and remain byte-for-byte deterministic under captured
 * output. Shell scripts use the matching `scripts/terminal-colors.sh`.
 *
 * Blue marks structure (walk headers, tiers, case labels), cyan marks
 * identifiers and paths, yellow marks checks and warnings, magenta marks
 * notes, and the verdict legend colours each key with its outcome colour.
 *
 * @module scripts.wizard-colors
 */

/** @type {Record<string, number>} */
const CODES = Object.freeze({
  bold: 1,
  dim: 2,
  red: 31,
  green: 32,
  yellow: 33,
  blue: 34,
  magenta: 35,
  cyan: 36,
});

const DISABLED = Boolean(process.env.NO_COLOR) || Boolean(process.env.STRDL_NO_COLOR);
const FORCED = Boolean(process.env.FORCE_COLOR) && process.env.FORCE_COLOR !== '0';

/**
 * Whether ANSI colour should be emitted.
 *
 * Decided once at module load so every wizard in a process agrees.
 */
export const ENABLED = !DISABLED && (FORCED || Boolean(process.stdout.isTTY));

/**
 * Wrap text in one ANSI style when colour is enabled.
 *
 * Unknown style names return the original text instead of throwing, so a
 * future wizard can pass a style from shared data without breaking a run.
 *
 * @param {string} name - Style name from `CODES`.
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text, or `text` unchanged when colour is disabled.
 */
export function paint(name, text) {
  const code = CODES[name];
  if (!ENABLED || !code) return String(text);
  return `\u001b[${code}m${text}\u001b[0m`;
}

/**
 * Render text in bold for headings and case titles.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function bold(text) {
  return paint('bold', text);
}

/**
 * Render text dimmed for secondary information such as saved paths.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function dim(text) {
  return paint('dim', text);
}

/**
 * Render text green for passing counts and successful actions.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function green(text) {
  return paint('green', text);
}

/**
 * Render text red for failures.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function red(text) {
  return paint('red', text);
}

/**
 * Render text yellow for prompts, checks, warnings and skipped counts.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function yellow(text) {
  return paint('yellow', text);
}

/**
 * Render text cyan for identifiers and file paths.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function cyan(text) {
  return paint('cyan', text);
}

/**
 * Render text blue for walk headers, tiers and case labels.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function blue(text) {
  return paint('blue', text);
}

/**
 * Render text magenta for notes and the note count.
 *
 * @param {string} text - Text to wrap.
 * @returns {string} Styled text.
 */
export function magenta(text) {
  return paint('magenta', text);
}

/**
 * Render the interactive verdict legend with one colour per key.
 *
 * Only the bracketed key is coloured, matching the outcome colours used in the
 * summary: pass green, fail red, skip yellow, note magenta, relaunch cyan and
 * quit dim. With colour off the result is byte-for-byte the original legend.
 *
 * @returns {string} Prompt ending in `: ` for `readline.question`.
 */
export function verdict_prompt() {
  return `  ${green('[p]')}ass/${red('[f]')}ail/${yellow('[s]')}kip/`
    + `${magenta('[n]')}ote/${cyan('[r]')}elaunch/${dim('[q]')}uit: `;
}

/**
 * Render the follow-up key hint with the same colours as the verdict legend.
 *
 * @returns {string} Hint ending in a newline for direct stdout writing.
 */
export function verdict_keys() {
  return `  Enter ${green('p')}, ${red('f')}, ${yellow('s')}, ${magenta('n')}, `
    + `${cyan('r')}, or ${dim('q')}.\n`;
}
