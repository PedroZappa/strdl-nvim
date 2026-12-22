/**
 * Whole-buffer pattern combination for the hidden Strudel page.
 *
 * The Strudel REPL evaluates only the final expression of a script, so
 * standalone expression statements must be combined into a single `stack(...)`
 * call while declarations stay as a preamble. Labeled statements (`$:` and
 * named labels) are unwrapped into their expression bodies: the vendored
 * `@strudel/web@1.3.0` bundle carries two Pattern classes, so the transpiler's
 * `.p(label)` call fails on the global `s(...)` pattern class. Stacking the
 * bodies preserves parallel playback of multi-pattern buffers without relying
 * on `.p(label)`. This module keeps the pure classification step testable
 * without a browser.
 *
 * @module strdl-helper/public/combine-patterns
 */
import { logicalStatements } from './logical-source.mjs';

/** Predicate for top-level declaration and import/export statements. */
/** @type {RegExp} */
const DECLARATION_START = /^(const|let|var|function|class|import|export)\b/;

/** Prefix of a top-level Strudel label statement (`$:` or `drums:`). */
/** @type {RegExp} */
const LABEL_START = /^[A-Za-z_$][\w$]*\s*:\s*/;

/**
 * Collect declaration and import/export statements for a shared preamble.
 *
 * Used by both whole-buffer combination and per-widget capture so imported
 * bindings stay in scope in both paths.
 *
 * @param {string} code - Source text to scan.
 * @returns {string} Declaration statements joined by newlines.
 */
export function declarationPreamble(code) {
  return logicalStatements(code)
    .map((statement) => statement.text.trim())
    .filter((text) => DECLARATION_START.test(text))
    .join('\n');
}

/**
 * Remove a top-level `$:` or named label prefix from statement text.
 *
 * @param {string} text - Statement text to unwrap.
 * @returns {string} Text without the label prefix.
 */
export function stripLabel(text) {
  return String(text || '').replace(LABEL_START, '');
}

/**
 * Combine standalone expression statements into one `stack(...)` evaluation.
 *
 * Preserves declaration and import statements ahead of the stacked expressions
 * and unwraps `$:` / named label statements into their expression bodies.
 * Returns the original source when fewer than two expressions are present,
 * except for a single labeled statement whose label prefix is removed.
 *
 * @param {string} code - Source text to combine.
 * @returns {string} Code ready for `strudelMirror.evaluate`.
 */
export function combinePatternLines(code) {
  const statements = logicalStatements(code);
  const preamble = [];
  const expressions = [];
  for (const statement of statements) {
    const text = statement.text.trim();
    const plain = text.replace(/[,;\s]+$/, '');
    if (DECLARATION_START.test(plain)) {
      preamble.push(text);
    } else {
      expressions.push(stripLabel(plain.replace(/;\s*$/, '')));
    }
  }
  if (expressions.length === 0) {
    return String(code || '');
  }
  const prefix = preamble.length > 0 ? preamble.join('\n') + '\n' : '';
  if (expressions.length === 1) {
    const labeled = statements.some((item) =>
      LABEL_START.test(item.text.trim().replace(/[,;\s]+$/, '')));
    return labeled ? prefix + expressions[0] : String(code || '');
  }
  return prefix + 'stack(\n' + expressions.join(',\n') + '\n)';
}
