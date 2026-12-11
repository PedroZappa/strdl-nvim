// Multi-line evaluations are rewritten into a `stack(...)` program by
// combinePatternLines in public/index.html. Strudel reports source locations
// relative to that generated program, but the editor maps them against the
// user's buffer. Build a bounded offset translator so pattern_events carry
// offsets in the original code. Pure and dependency-free for the gate.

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
  let evalOffset = 0;
  for (const raw of evalLines) {
    const core = raw.replace(/,+$/, '').trimEnd();
    let bestLine = -1;
    let bestLength = 0;
    if (core.length > 0) {
      for (let index = 0; index < sourceLines.length; index += 1) {
        const candidate = sourceLines[index].trim().replace(/;\s*$/, '');
        const limit = Math.min(core.length, candidate.length);
        let length = 0;
        while (length < limit && core[length] === candidate[length]) {
          length += 1;
        }
        if (length > bestLength) {
          bestLength = length;
          bestLine = index;
        }
      }
    }
    if (bestLine >= 0) {
      const base = raw.indexOf(core);
      for (let index = 0; index < bestLength; index += 1) {
        translated[evalOffset + base + index] = sourceStarts[bestLine] + index;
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
