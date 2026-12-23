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

/**
 * Full-window methods whose frames read live Web Audio analyser samples.
 *
 * These upstream methods attach an analyser through `.analyze(id)` before
 * drawing; stripping their calls for offscreen painting must preserve that
 * analyser attachment so `getAnalyzerData` does not return undefined.
 */
export const FULL_WINDOW_ANALYSER_METHODS = Object.freeze([
  'scope', 'tscope', 'fscope', 'spectrum',
]);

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
 * Accepts a non-code-masked string of equal length so parentheses inside
 * strings and comments never affect bracket matching.
 *
 * @param {string} code - Source text or its non-code mask.
 * @param {number} open - Zero-based index of the opening `(`.
 * @returns {number} Index just past the matching `)`, or -1 when unbalanced.
 */
export function closingParen(code, open) {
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
 * global `pianoroll(expr)` / `pitchwheel(expr)` calls become `expr` so the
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
  /** @type {Array<{start: number, end: number, replacement: string}>} */
  const edits = [];
  const chained = new RegExp(`\\.(${METHOD_PATTERN})\\s*\\(`, 'g');
  for (const match of masked.matchAll(chained)) {
    const open = match.index + match[0].lastIndexOf('(');
    const end = closingParen(masked, open);
    if (end > 0) edits.push({ start: match.index, end, replacement: '' });
  }
  const globalCall = new RegExp(`(^|[^.\\w$])(${GLOBAL_METHODS.join('|')})\\s*\\(`, 'g');
  for (const match of masked.matchAll(globalCall)) {
    const nameOffset = match.index + match[1].length;
    const open = match.index + match[0].lastIndexOf('(');
    const end = open < 0 ? -1 : closingParen(masked, open);
    if (end > 0) {
      // Remove the wrapper name and both of its parentheses, preserving expr.
      edits.push({ start: nameOffset, end: open + 1, replacement: '' });
      edits.push({ start: end - 1, end, replacement: '' });
    }
  }
  // Nested calls produce overlapping edits against the original offsets; keep
  // only the outermost edit so offsets stay valid when applied in reverse.
  const outer = edits.filter((edit) => !edits.some((other) => other !== edit
    && other.start <= edit.start && other.end >= edit.end
    && (other.start !== edit.start || other.end !== edit.end)));
  outer.sort((a, b) => b.start - a.start);
  let out = code;
  for (const edit of outer) {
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
  const end = closingParen(maskNonCode(code), open);
  return end > 0 ? code.slice(open + 1, end - 1) : '';
}

/**
 * Build the analyser attachment appended to the evaluated pattern.
 *
 * Full-window `scope`/`tscope`/`fscope`/`spectrum` calls are stripped from the
 * code sent to the REPL so the hidden page can paint them on its own canvas,
 * but upstream still needs an `.analyze(1)` control for the Web Audio output
 * to populate analyser 1. Returns `.analyze(1)` once when any of those calls
 * appears outside strings and comments, or an empty string otherwise.
 *
 * @param {any} code - Original user source text.
 * @returns {string} `.analyze(1)` or an empty string.
 */
export function fullWindowAnalyserSuffix(code) {
  if (typeof code !== 'string' || code.length === 0) {
    return '';
  }
  const masked = maskNonCode(code);
  const chained = new RegExp(`\\.(${FULL_WINDOW_ANALYSER_METHODS.join('|')})\\s*\\(`, 'g');
  return chained.test(masked) ? '.analyze(1)' : '';
}

/**
 * Choose the background widget key for one full-window frame set.
 *
 * A full-window placement occupies a single negative-z layer. Multiple
 * detected methods are composited into one frame under `'composite'` instead of
 * emitting competing `<method>:background` placements that would clear each
 * other on every poll. `'animate'` is handled by its own hook and ignored.
 *
 * @param {any} methods - Detected full-window method names.
 * @returns {string} Single method name, `'composite'`, or `''` when none paint.
 */
export function fullWindowCompositeKey(methods) {
  const painters = Array.isArray(methods)
    ? methods.filter((method) => method !== 'animate') : [];
  if (painters.length === 0) return '';
  return painters.length === 1 ? painters[0] : 'composite';
}

/**
 * Attach analyser 1 to the last code line of a stripped pattern.
 *
 * Evaluated buffers keep trailing comments and metadata lines, so appending
 * `.analyze(1)` to the end of the whole buffer would place it on a new line
 * after comments and fail to attach. Trailing blank/comment-only lines (using
 * the shared non-code mask) are dropped and the suffix is appended to the last
 * code line, unless that line is a declaration or block end.
 *
 * @param {any} targetCode - Stripped code to modify.
 * @param {any} [sourceCode=targetCode] - Original source used for detection.
 * @returns {any} The target code with `.analyze(1)` attached when required;
 *   non-string input is returned unchanged.
 */
export function attachFullWindowAnalyser(targetCode, sourceCode = targetCode) {
  if (typeof targetCode !== 'string' || targetCode.length === 0) {
    return targetCode;
  }
  const suffix = fullWindowAnalyserSuffix(sourceCode);
  if (suffix === '') {
    return targetCode;
  }
  const lines = targetCode.split('\n');
  const masked = maskNonCode(targetCode).split('\n');
  let last = lines.length - 1;
  while (last >= 0 && masked[last].trim() === '') {
    last -= 1;
  }
  if (last < 0
    || /^\s*(const|let|var|function|class)\b/.test(masked[last])
    || /[}\]]\s*$/.test(masked[last])) {
    return targetCode;
  }
  lines[last] = lines[last].replace(/[,;\s]+$/, '') + suffix;
  return lines.slice(0, last + 1).join('\n');
}
