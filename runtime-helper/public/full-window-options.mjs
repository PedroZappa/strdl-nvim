/**
 * Pure helpers for underscoreless full-window Strudel draw methods.
 *
 * Upstream `pianoroll()`, `punchcard()`, `wordfall()`, `spiral()`,
 * `pitchwheel()`, `scope()`/`tscope()`, `fscope()`, `spectrum()` and
 * `animate()` paint a whole `#test-canvas` with their own rAF loop. The hidden
 * page strips those calls from the code sent to `repl.evaluate` (they return
 * `this` upstream, so composition is unchanged) and paints the matching pinned
 * painter on a bounded hidden offscreen canvas driven by the helper poll.
 *
 * @module strdl-helper/public/full-window-options
 */

/** Underscoreless canvas methods mapped to full-window background frames. */
export const FULL_WINDOW_METHODS = Object.freeze([
  'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel',
  'scope', 'tscope', 'fscope', 'spectrum', 'animate',
]);

/** Bounded full-window frame dimensions (within INLINE_IMAGE_LIMITS). */
export const FULL_WINDOW_WIDTH = 960;
/** Bounded full-window frame height (within INLINE_IMAGE_LIMITS). */
export const FULL_WINDOW_HEIGHT = 540;

const METHOD_PATTERN = FULL_WINDOW_METHODS.join('|');
const GLOBAL_METHODS = ['pianoroll', 'pitchwheel'];

/**
 * Blank comments and quoted strings while preserving byte offsets and newlines.
 *
 * Used before method detection so `.pianoroll(` inside a mini-notation string
 * or comment never triggers a full-window frame.
 *
 * @param {string} code - Source text.
 * @returns {string} Same-length text with non-code regions blanked.
 */
export function maskNonCode(code) {
  const out = [];
  let start = 0;
  let pos = 0;
  const len = code.length;
  while (pos < len) {
    const ch = code[pos];
    const next = pos + 1 < len ? code[pos + 1] : '';
    let end = null;
    let keepNewlines = false;
    if ((ch === '/' && (next === '/' || next === '*')) || (ch === '-' && next === '-')) {
      if (next === '*') {
        const close = code.indexOf('*/', pos + 2);
        end = close < 0 ? len : close + 2;
        keepNewlines = true;
      } else {
        const nl = code.indexOf('\n', pos + 2);
        end = nl < 0 ? len : nl;
      }
    } else if (ch === '"' || ch === "'" || ch === '`') {
      let scan = pos + 1;
      while (scan < len) {
        if (code[scan] === '\\') {
          scan += 2;
        } else if (code[scan] === ch) {
          break;
        } else {
          scan += 1;
        }
      }
      end = Math.min(scan + 1, len);
      keepNewlines = true;
    }
    if (end !== null) {
      out.push(code.slice(start, pos));
      const masked = code.slice(pos, end);
      out.push(keepNewlines ? masked.replace(/[^\n]/g, ' ') : ' '.repeat(masked.length));
      start = end;
      pos = end;
    } else {
      pos += 1;
    }
  }
  out.push(code.slice(start));
  return out.join('');
}

/**
 * Find the end of a balanced parenthesised argument list starting at `open`.
 *
 * @param {string} code - Source text.
 * @param {number} open - Zero-based index of the opening `(`.
 * @returns {number} Index just past the matching `)`, or -1 when unbalanced.
 */
function closingParen(code, open) {
  let depth = 0;
  for (let at = open; at < code.length; at += 1) {
    if (code[at] === '(') depth += 1;
    else if (code[at] === ')') {
      depth -= 1;
      if (depth === 0) return at + 1;
    }
  }
  return -1;
}

/**
 * Detect underscoreless full-window method calls in source order.
 *
 * Returns unique method names found outside strings and comments, including
 * global `pianoroll(...)` / `pitchwheel(...)` calls.
 *
 * @param {any} code - Source text, or a non-string value.
 * @returns {string[]} Unique detected method names.
 */
export function detectFullWindowMethods(code) {
  if (typeof code !== 'string' || code.length === 0) {
    return [];
  }
  const masked = maskNonCode(code);
  const found = [];
  const seen = new Set();
  const chained = new RegExp(`\\.(${METHOD_PATTERN})\\s*\\(`, 'g');
  for (const match of masked.matchAll(chained)) {
    if (!seen.has(match[1])) {
      seen.add(match[1]);
      found.push(match[1]);
    }
  }
  const globalCall = new RegExp(`(^|[^.\\w$])(${GLOBAL_METHODS.join('|')})\\s*\\(`, 'g');
  for (const match of masked.matchAll(globalCall)) {
    if (!seen.has(match[2])) {
      seen.add(match[2]);
      found.push(match[2]);
    }
  }
  return found;
}

/**
 * Remove underscoreless full-window calls from code handed to `repl.evaluate`.
 *
 * Chained `.method(...)` calls are removed (they return `this` upstream);
 * global `pianoroll(expr)` / `pitchwheel(expr)` calls become `(expr)` so the
 * contained pattern is preserved. Detection uses `maskNonCode`, while removal
 * operates on the original text; line breaks are kept verbatim.
 *
 * @param {any} code - Source text, or a non-string value.
 * @returns {any} The input unchanged for non-strings; otherwise cleaned text.
 */
export function stripFullWindowCalls(code) {
  if (typeof code !== 'string' || code.length === 0) {
    return code;
  }
  const masked = maskNonCode(code);
  const edits = [];
  const chained = new RegExp(`\\.(${METHOD_PATTERN})\\s*\\(`, 'g');
  for (const match of masked.matchAll(chained)) {
    const open = match.index + match[0].lastIndexOf('(');
    const end = closingParen(code, open);
    if (end > 0) edits.push({ start: match.index, end, replacement: '' });
  }
  const globalCall = new RegExp(`(^|[^.\\w$])(${GLOBAL_METHODS.join('|')})\\s*\\(`, 'g');
  for (const match of masked.matchAll(globalCall)) {
    const nameOffset = match.index + match[1].length;
    const open = nameOffset + match[0].lastIndexOf('(');
    const end = open < 0 ? -1 : closingParen(code, open);
    if (end > 0) edits.push({ start: nameOffset, end: open, replacement: '' });
  }
  edits.sort((a, b) => b.start - a.start);
  let out = code;
  for (const edit of edits) {
    out = out.slice(0, edit.start) + edit.replacement + out.slice(edit.end);
  }
  return out;
}

/**
 * Extract the argument text of the first call to one full-window method.
 *
 * Uses `maskNonCode` to avoid matches inside strings/comments, then returns
 * the original argument substring so `widgetOptions()` can parse it. Returns
 * an empty string when no call is found or parentheses are unbalanced.
 *
 * @param {any} code - Source text, or a non-string value.
 * @param {string} method - Method name from `FULL_WINDOW_METHODS`.
 * @returns {string} Argument text of the first matching call.
 */
export function extractFullWindowArgs(code, method) {
  if (typeof code !== 'string' || !FULL_WINDOW_METHODS.includes(method)) {
    return '';
  }
  const masked = maskNonCode(code);
  const chained = new RegExp(`\\.${method}\\s*\\(`, 'g');
  let match = chained.exec(masked);
  let open = match ? match.index + match[0].lastIndexOf('(') : -1;
  if (open < 0) {
    const globalCall = new RegExp(`(^|[^.\\w$])${method}\\s*\\(`, 'g');
    match = globalCall.exec(masked);
    if (match) open = match.index + match[0].lastIndexOf('(');
  }
  if (open < 0) {
    return '';
  }
  const end = closingParen(code, open);
  return end > 0 ? code.slice(open + 1, end - 1) : '';
}
