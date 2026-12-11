// Logical statement and graphics-call scanning for the hidden page. The LSP
// formatter turns a one-line chained graphics call into several physical lines;
// scanning by line breaks both `combinePatternLines` and per-line widget capture.
// This module keeps the original line breaks in each statement, so source
// offsets and option parsing still line up with the user's buffer. Pure and
// dependency-free so the deterministic gate can check it without a browser.

const OPENERS = { '(': ')', '[': ']', '{': '}' };
const CLOSERS = new Set(Object.values(OPENERS));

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

function lineOffsets(lines) {
  const offsets = [];
  let offset = 0;
  for (const line of lines) {
    offsets.push(offset);
    offset += line.length + 1;
  }
  return offsets;
}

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
