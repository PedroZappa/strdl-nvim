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
 * Replace comments and quoted/template contents with spaces, preserving offsets.
 *
 * Covers `//`, `--` and `/* *\/` comments plus `"..."`, `'...'` and backtick
 * template literals with their escape sequences. Keeping newlines and exact
 * character offsets lets every scanner work on the masked text while slicing
 * the original source for statement text and call arguments.
 *
 * @param {any} code - Source text, coerced with `String(code || '')`.
 * @returns {{masked: string, openAtLineEnd: boolean[]}} Masked code and a
 *   per-line flag marking an unclosed string, template or block comment.
 * @private
 */
function maskNonCode(code) {
  const source = String(code || '');
  let out = '';
  let line = 0;
  /** @type {boolean[]} */
  const openAtLineEnd = [];
  /** @type {string|null} */
  let open = null;
  /**
   * Append text while recording whether a quote or block comment is open at
   * each physical line break.
   *
   * @param {string} text - Text to emit, possibly containing newlines.
   * @returns {void}
   */
  const emit = (text) => {
    for (const ch of text) {
      if (ch === '\n') {
        openAtLineEnd[line] = open !== null;
        line++;
      }
      out += ch;
    }
  };
  let index = 0;
  while (index < source.length) {
    const ch = source[index];
    const next = source[index + 1];
    if (!open && ((ch === '/' && next === '/') || (ch === '-' && next === '-'))) {
      while (index < source.length && source[index] !== '\n') {
        emit(' ');
        index++;
      }
      continue;
    }
    if (!open && ch === '/' && next === '*') {
      open = '/*';
      emit('  ');
      index += 2;
      while (index < source.length) {
        if (source[index] === '*' && source[index + 1] === '/') {
          open = null;
          emit('  ');
          index += 2;
          break;
        }
        emit(source[index] === '\n' ? '\n' : ' ');
        index++;
      }
      continue;
    }
    if (!open && (ch === '"' || ch === "'" || ch === '`')) {
      open = ch;
      emit(' ');
      index++;
      while (index < source.length) {
        const value = source[index];
        if (value === '\\' && index + 1 < source.length) {
          emit(source[index + 1] === '\n' ? ' \n' : '  ');
          index += 2;
          continue;
        }
        if (value === ch) {
          open = null;
          emit(' ');
          index++;
          break;
        }
        emit(value === '\n' ? '\n' : ' ');
        index++;
      }
      continue;
    }
    emit(ch);
    index++;
  }
  openAtLineEnd[line] = open !== null;
  return { masked: out, openAtLineEnd };
}

/**
 * Compute the net bracket depth change across one physical line.
 *
 * Expects masked text from `maskNonCode()`, so brackets inside strings,
 * templates and comments are already excluded.
 *
 * @param {string} line - One masked physical source line.
 * @returns {number} Net open-minus-close bracket count for the line.
 * @private
 */
function bracketDelta(line) {
  let depth = 0;
  for (const ch of line) {
    if (OPENERS[ch]) depth++;
    else if (CLOSERS.has(ch)) depth--;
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
 * @param {{masked: string, openAtLineEnd: boolean[]}|null} [precomputed=null] -
 *   Masking result from `maskNonCode` when the caller already computed it.
 * @returns {LogicalStatement[]} Statements in source order with absolute
 *   offsets and zero-based line bounds.
 */
export function logicalStatements(code, precomputed = null) {
  const source = String(code || '');
  const { masked, openAtLineEnd } = precomputed || maskNonCode(source);
  const lines = source.split('\n');
  const codeLines = masked.split('\n');
  const offsets = lineOffsets(lines);
  const statements = [];
  let current = null;
  let depth = 0;
  for (const [index, raw] of lines.entries()) {
    if (!current && codeLines[index].trim() === '') {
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
    depth += bracketDelta(codeLines[index]);
    let nextIndex = index + 1;
    while (nextIndex < codeLines.length && codeLines[nextIndex].trim() === '') {
      nextIndex++;
    }
    const nextTrimmed = codeLines[nextIndex]?.trim() ?? '';
    const chainContinues = nextTrimmed.startsWith('.') && !nextTrimmed.startsWith('..');
    if (depth <= 0 && !chainContinues && !openAtLineEnd[index]) {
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
  const maskResult = maskNonCode(source);
  const { masked } = maskResult;
  const statements = logicalStatements(source, maskResult);
  const calls = [];
  let statementIdx = 0;
  for (let index = 0; index < masked.length; index++) {
    const method = methods.find((name) => masked.startsWith('.' + name, index));
    if (!method) continue;
    let cursor = index + method.length + 1;
    while (/\s/.test(masked[cursor] || '')) cursor++;
    if (masked[cursor] !== '(') continue;
    let depth = 0;
    let close = -1;
    for (let at = cursor; at < masked.length; at++) {
      const value = masked[at];
      if (OPENERS[value]) {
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
    // Calls and statements are both in source order; advance a single cursor
    // instead of copying and reversing the statement list on every match.
    while (statementIdx < statements.length && statements[statementIdx].end <= index) {
      statementIdx++;
    }
    const candidate = statements[statementIdx];
    const statement = candidate && candidate.start <= index && index < candidate.end
      ? candidate : null;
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

/**
 * Extract the enclosing call argument containing one graphics call.
 *
 * For a widget call nested in `stack(a, b, c)`, the enclosing logical
 * statement spans all sibling arguments; evaluating the whole statement would
 * render the siblings' notes in that widget. This helper scans backwards to
 * the argument's `(` or `,` and forwards past its chained transformations to
 * the next `,` or closing bracket, keeping later transformations on the same
 * argument while excluding sibling arguments.
 *
 * @param {any} code - Full source passed to the capture scanner.
 * @param {GraphicsCall} call - Call discovered by `findCalls()`.
 * @returns {string} The argument expression containing the call.
 */
export function argumentOfCall(code, call) {
  const statement = typeof call.statement === 'string' ? call.statement : '';
  const statementStart = Number(call.statementStart) || 0;
  const callStart = Number(call.start) || 0;
  const callEnd = Number(call.end) || 0;
  if (callStart < statementStart || callEnd < callStart) return statement;
  const { masked } = maskNonCode(String(code || ''));
  const local = masked.slice(statementStart, statementStart + statement.length);
  const from = Math.max(0, callStart - statementStart);
  const end = Math.min(local.length, callEnd - statementStart);

  let depth = 0;
  let argStart = 0;
  for (let index = from - 1; index >= 0; index -= 1) {
    const ch = local[index];
    if (CLOSERS.has(ch)) depth += 1;
    else if (OPENERS[ch]) {
      if (depth === 0) {
        argStart = index + 1;
        break;
      }
      depth -= 1;
    } else if (ch === ',' && depth === 0) {
      argStart = index + 1;
      break;
    }
  }

  depth = 0;
  let argEnd = local.length;
  for (let index = end; index < local.length; index += 1) {
    const ch = local[index];
    if (OPENERS[ch]) depth += 1;
    else if (CLOSERS.has(ch)) {
      if (depth === 0) {
        argEnd = index;
        break;
      }
      depth -= 1;
    } else if (ch === ',' && depth === 0) {
      argEnd = index;
      break;
    }
  }
  return statement.slice(argStart, argEnd).trim();
}
