/**
 * Offset translation for generated `stack(...)` evaluation programs.
 *
 * combinePatternLines in public/index.html rewrites multi-line evaluations into
 * a `stack(...)` program. Strudel reports source locations relative to that
 * generated program, but the editor maps them against the user's buffer, so
 * this module builds a bounded translator that converts generated offsets back
 * into original source offsets for `pattern_events`. It is pure and
 * dependency-free so the deterministic gate can check it without a browser.
 *
 * @module strdl-helper/public/source-offset-map
 */
// Multi-line evaluations are rewritten into a `stack(...)` program by
// combinePatternLines in public/index.html. Strudel reports source locations
// relative to that generated program, but the editor maps them against the
// user's buffer. Build a bounded offset translator so pattern_events carry
// offsets in the original code. Pure and dependency-free for the gate.

/**
 * Build a translator from generated-program offsets to original source offsets.
 *
 * Each evaluated line is matched to the original source line with the longest
 * common trimmed prefix (leading and trailing whitespace, trailing commas and a
 * trailing semicolon are ignored);
 * when several lines tie, the first unused line wins so identical source lines
 * are assigned in order to their own generated statement. A fully consumed best
 * match can still be reused rather than left unmapped. That prefix's characters
 * are mapped one-to-one to absolute offsets in the user's text, starting after
 * leading whitespace. Synthetic characters such as
 * `stack(`, commas and newlines inherit the last matched source offset so an
 * offset inside a generated line cannot point past its source line. The returned
 * function clamps non-finite input to 0, clamps indices to the evaluated text
 * length, and clamps output to the source length.
 *
 * @param {any} code - Original user source text, coerced with String().
 * @param {any} evaluatedCode - Generated `stack(...)` program, coerced with
 *   String().
 * @returns {function(number):number} Function mapping an offset in
 *   `evaluatedCode` to an offset in `code`; never throws for bad offsets.
 */
export function buildSourceOffsetMap(code, evaluatedCode) {
  const source = String(code || '');
  const evaluated = String(evaluatedCode || '');
  const sourceLines = source.split('\n');
  const evalLines = evaluated.split('\n');

  const sourceStarts = [];
  let sourceOffset = 0;
  for (const line of sourceLines) {
    const leading = line.length - line.trimStart().length;
    sourceStarts.push(sourceOffset + leading);
    sourceOffset += line.length + 1;
  }

  const translated = new Array(evaluated.length + 1);
  /** Source lines already chosen for an earlier generated line, so duplicates stay ordered. */
  const matchedLines = new Set();
  let evalOffset = 0;
  for (const raw of evalLines) {
    // Trim both ends: chained continuations are indented, while candidates are
    // trimmed lines. Keeping the leading indent here would give them no prefix
    // match and collapse their offsets onto the preceding line's last token.
    const core = raw.trim().replace(/,+$/, '').trimEnd();
    let bestLine = -1;
    let bestLength = 0;
    /** Prefix match length for each source line, reused for the unused-line tie break. */
    const lengths = [];
    if (core.length > 0) {
      for (let index = 0; index < sourceLines.length; index += 1) {
        const candidate = sourceLines[index].trim().replace(/;\s*$/, '');
        const limit = Math.min(core.length, candidate.length);
        let length = 0;
        while (length < limit && core[length] === candidate[length]) {
          length += 1;
        }
        lengths[index] = length;
        if (length > bestLength) {
          bestLength = length;
          bestLine = index;
        }
      }
    }
    if (bestLine >= 0) {
      let chosen = bestLine;
      if (bestLength > 0) {
        for (let index = 0; index < lengths.length; index += 1) {
          if (lengths[index] === bestLength && !matchedLines.has(index)) {
            chosen = index;
            break;
          }
        }
      }
      matchedLines.add(chosen);
      const base = raw.indexOf(core);
      for (let index = 0; index < bestLength; index += 1) {
        translated[evalOffset + base + index] = sourceStarts[chosen] + index;
      }
    }
    evalOffset += raw.length + 1;
  }

  // Synthetic characters (stack(, commas, newlines) inherit the last matched
  // source offset so an offset inside a generated line cannot point past it.
  let previous = 0;
  for (let index = 0; index <= evaluated.length; index += 1) {
    if (typeof translated[index] === 'number') {
      previous = translated[index];
    } else {
      translated[index] = previous;
    }
  }
  const limit = source.length;
  return (offset) => {
    if (!Number.isFinite(offset)) return 0;
    const index = Math.max(0, Math.min(Math.floor(offset), evaluated.length));
    return Math.min(translated[index] ?? 0, limit);
  };
}
