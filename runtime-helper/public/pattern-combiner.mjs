/**
 * Pattern composition for the hidden page.
 *
 * Strudel's REPL evaluates only the final expression of a plain multi-line
 * buffer, so standalone unlabelled expressions are combined with `stack()` and
 * declarations stay as a preamble. Strudel label syntax (`$:` or `$name:`) is
 * handled by the REPL transpiler at statement level; wrapping a label inside
 * `stack(...)` produces invalid JavaScript. Labelled buffers are passed through
 * unchanged. This module is pure and dependency-free so the deterministic gate
 * can check composition without a browser.
 *
 * @module strdl-helper/public/pattern-combiner
 */
import { logicalStatements } from './logical-source.mjs';

/** Declaration forms kept as a preamble instead of stacked as patterns. */
const DECLARATION = /^(const|let|var|function|class|import|export)\b/;

/** Strudel label prefix on a trimmed logical statement. */
const LABEL = /^\$[\w$]*\s*:/;

/**
 * Collect declaration and import/export statements for a shared preamble.
 *
 * Used by per-widget capture so imported bindings stay in scope when a
 * graphics call is evaluated in isolation.
 *
 * @param {string} code - Source text to scan.
 * @returns {string} Declaration statements joined by newlines.
 */
export function declarationPreamble(code) {
  return logicalStatements(code)
    .map((statement) => statement.text.trim())
    .filter((text) => DECLARATION.test(text))
    .join('\n');
}

/**
 * Compose source text for Strudel evaluation.
 *
 * Labelled buffers are returned verbatim so Strudel's own transpiler keeps the
 * label statements intact. Otherwise declarations are emitted first and two or
 * more standalone expressions become one `stack(...)` call; a single expression
 * or an empty buffer is returned verbatim. Original line breaks inside a
 * logical statement are preserved.
 *
 * @param {any} code - Source text, coerced with `String(code || '')`.
 * @returns {string} Source to hand to Strudel's evaluation entrypoint.
 */
export function combinePatternLines(code) {
  const source = String(code || '');
  const statements = logicalStatements(source).map((statement) =>
    statement.text.trim()
  );
  if (statements.some((text) => LABEL.test(text))) {
    return source;
  }

  const preamble = [];
  const expressions = [];
  for (const text of statements) {
    const normalized = text.replace(/[,;\s]+$/, '');
    if (DECLARATION.test(normalized)) {
      preamble.push(text);
    } else {
      expressions.push(normalized.replace(/;\s*$/, ''));
    }
  }
  if (expressions.length < 2) {
    return source;
  }
  const prefix = preamble.length > 0 ? preamble.join('\n') + '\n' : '';
  return prefix + 'stack(\n' + expressions.join(',\n') + '\n)';
}
