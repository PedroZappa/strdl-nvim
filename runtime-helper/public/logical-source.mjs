/**
 * Logical statement and graphics-call scanning for the hidden page.
 *
 * The LSP formatter turns a one-line chained graphics call into several
 * physical lines, so scanning by line breaks both `combinePatternLines` and
 * per-line widget capture. This module keeps the original line breaks inside
 * each statement, which lets source offsets and option parsing stay aligned
 * with the user's buffer. It is pure and dependency-free so the deterministic
 * gate can check it without a browser; its results drive the hidden page's
 * per-line widget capture and the partial evaluation up to a graphics call.
 *
 * @module strdl-helper/public/logical-source
 */

/**
 * A logical statement reconstructed from one or more physical source lines.
 *
 * Offsets are absolute into the original source text and `text` preserves its
 * original line breaks, so callers can evaluate or map the exact user text.
 *
 * @typedef {object} LogicalStatement
 * @property {string} text - Statement text with original line breaks kept.
 * @property {number} start - Absolute offset of the first non-whitespace char.
 * @property {number} end - Absolute offset just past the last character.
 * @property {number} startLine - Zero-based index of the first physical line.
 * @property {number} endLine - Zero-based index of the last physical line.
 */

/**
 * A graphics or widget call discovered in source text.
 *
 * @typedef {object} GraphicsCall
 * @property {string} name - Matched method name, without the leading dot.
 * @property {string} args - Raw text between the opening and closing parens.
 * @property {number} start - Absolute offset of the leading dot.
 * @property {number} end - Absolute offset just past the closing parenthesis.
 * @property {string} statement - Full text of the enclosing logical statement.
 * @property {number} statementStart - Absolute offset where that statement
 *   begins; lets callers evaluate only up to the graphics call.
 */
// Logical statement and graphics-call scanning for the hidden page. The LSP
// formatter turns a one-line chained graphics call into several physical lines;
// scanning by line breaks both `combinePatternLines` and per-line widget capture.
// This module keeps the original line breaks in each statement, so source
// offsets and option parsing still line up with the user's buffer. Pure and
// dependency-free so the deterministic gate can check it without a browser.

/**
 * Bracket pairing used for depth tracking in both scanners.
 *
 * Maps each opener to its closer; CLOSERS is the reverse lookup set built from
 * the same values. Kept shared so depth is counted identically in
 * bracketDelta() and findCalls().
 */
/** @type {Record<string, string>} */
const OPENERS = { '(': ')', '[': ']', '{': '}' };
/**
 * Set of all closing brackets, derived from the values of OPENERS.
 */
const CLOSERS = new Set(Object.values(OPENERS));

/**
 * Compute the net bracket depth change across one physical line.
 *
 * Quoted strings and their escape sequences are skipped, and both `//` and
 * `--` comments terminate the scan, so brackets inside strings or comments do
 * not affect depth.
 *
 * @param {string} line - One physical source line.
 * @returns {number} Net open-minus-close bracket count for the line.
 * @private
 */
function bracketDelta(line) {
  let depth = 0;
  let quote = null;
  for (let index = 0; index < line.length; index++) {
    const ch = line[index];
    if (quote) {
      if (ch === '\\') index++;
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === '/' && line[index + 1] === '/') break;
    if (ch === '-' && line[index + 1] === '-') break;
    if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (OPENERS[ch]) {
      depth++;
    } else if (CLOSERS.has(ch)) {
      depth--;
    }
  }
  return depth;
}

/**
 * Compute the starting character offset of each physical line.
 *
 * Assumes newline-terminated lines: every offset advances by `line.length + 1`.
 *
 * @param {string[]} lines - Physical lines of the source text.
 * @returns {number[]} Absolute start offset for every line, in input order.
 * @private
 */
function lineOffsets(lines) {
  const offsets = [];
  let offset = 0;
  for (const line of lines) {
    offsets.push(offset);
    offset += line.length + 1;
  }
  return offsets;
}

/**
 * Split source into logical statements without losing original line breaks.
 *
 * The LSP formatter may turn a single chained graphics call into several
 * physical lines; scanning by line would break both combinePatternLines and
 * per-line widget capture. A statement is extended until bracket depth is
 * balanced and the next non-empty line does not continue a method chain (a
 * leading `.` that is not `..`). Blank and comment-only lines are skipped while
 * no statement is open; unterminated input is returned as one final statement.
 *
 * @param {any} code - Source text, coerced with `String(code || '')`.
 * @returns {LogicalStatement[]} Statements in source order with absolute
 *   offsets and zero-based line bounds.
 */
export function logicalStatements(code) {
  const lines = String(code || '').split('\n');
  const offsets = lineOffsets(lines);
  const statements = [];
  let current = null;
  let depth = 0;
  for (const [index, raw] of lines.entries()) {
    const trimmed = raw.trim();
    const comment = trimmed.startsWith('//') || trimmed.startsWith('--');
    if (!current && (trimmed === '' || comment)) {
      continue;
    }
    if (!current) {
      current = {
        text: raw,
        start: offsets[index] + raw.length - raw.trimStart().length,
        end: offsets[index] + raw.length,
        startLine: index,
        endLine: index,
      };
    } else {
      current.text += '\n' + raw;
      current.end = offsets[index] + raw.length;
      current.endLine = index;
    }
    depth += bracketDelta(raw);
    const next = lines[index + 1];
    const nextTrimmed = typeof next === 'string' ? next.trim() : '';
    const chainContinues = nextTrimmed.startsWith('.') && !nextTrimmed.startsWith('..');
    if (depth <= 0 && !chainContinues) {
      statements.push(current);
      current = null;
      depth = 0;
    }
  }
  if (current) statements.push(current);
  return statements;
}

/**
 * Locate calls to the given methods, ignoring comments and quoted strings.
 *
 * Scans the raw source for a leading dot plus a method name followed by an
 * argument list, then matches each call to its enclosing logical statement.
 * The returned `statementStart` lets the hidden page evaluate only the portion
 * of the buffer up to the graphics call and discard later transformations.
 * Calls whose parentheses are unbalanced are skipped.
 *
 * @param {any} code - Source text, coerced with `String(code || '')`.
 * @param {string[]} methods - Method names to match, without the leading dot.
 * @returns {GraphicsCall[]} Calls in source order with raw argument text and
 *   statement context.
 */
export function findCalls(code, methods) {
  const source = String(code || '');
  const statements = logicalStatements(source);
  const calls = [];
  let quote = null;
  for (let index = 0; index < source.length; index++) {
    const ch = source[index];
    if (quote) {
      if (ch === '\\') index++;
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === '/' && source[index + 1] === '/') {
      while (index < source.length && source[index] !== '\n') index++;
      continue;
    }
    if (ch === '-' && source[index + 1] === '-') {
      while (index < source.length && source[index] !== '\n') index++;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      continue;
    }
    const method = methods.find((name) => source.startsWith('.' + name, index));
    if (!method) continue;
    let cursor = index + method.length + 1;
    while (/\s/.test(source[cursor] || '')) cursor++;
    if (source[cursor] !== '(') continue;
    let depth = 0;
    let innerQuote = null;
    let close = -1;
    for (let at = cursor; at < source.length; at++) {
      const value = source[at];
      if (innerQuote) {
        if (value === '\\') at++;
        else if (value === innerQuote) innerQuote = null;
        continue;
      }
      if (value === '"' || value === "'") {
        innerQuote = value;
      } else if (OPENERS[value]) {
        depth++;
      } else if (CLOSERS.has(value)) {
        depth--;
        if (depth === 0) {
          close = at;
          break;
        }
      }
    }
    if (close < 0) continue;
    const statement = [...statements].reverse()
      .find((item) => item.start <= index && index < item.end);
    calls.push({
      name: method,
      args: source.slice(cursor + 1, close),
      start: index,
      end: close + 1,
      statement: statement ? statement.text : source.slice(index, close + 1),
      // Absolute source offset where the statement starts, so callers can
      // evaluate only up to the graphics call and drop later transformations.
      statementStart: statement ? statement.start : index,
    });
    index = close;
  }
  return calls;
}
