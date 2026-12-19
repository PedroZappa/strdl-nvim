/**
 * Chronological hap ordering for the pinned `@strudel/draw` pianoroll painter.
 *
 * The painter keeps a running colour: a hap without `value.color` inherits the
 * last coloured hap it sees. `queryArc` returns haps grouped by source pattern,
 * so stacked voices can collapse to one colour. Ordering by absolute onset
 * restores the web REPL's arrival order without changing the painter.
 *
 * @module strdl-helper/public/pianoroll-order
 */

/**
 * Minimal hap shape consumed by the ordering helper.
 *
 * @typedef {object} OrderedHap
 * @property {{begin?: {valueOf?: () => unknown}}|null} [whole] - Hap whole span.
 * @property {{begin?: {valueOf?: () => unknown}}|null} [part] - Hap part span.
 * @property {unknown} [begin] - Plain-number onset fallback.
 * @property {string|null} [color] - Per-hap colour, when present.
 * @property {string} [label] - Stable identifier used by callers.
 */

/**
 * Read a finite absolute onset from a hap.
 *
 * Accepts Strudel fractions through `valueOf`, plain numbers and a top-level
 * `begin` fallback. Non-finite values become zero so sorting stays total.
 *
 * @param {OrderedHap} hap - Pattern hap from queryArc.
 * @returns {number} Finite onset used for ordering.
 * @private
 */
function onset_of(hap) {
  const candidates = [
    hap?.whole?.begin?.valueOf?.(),
    hap?.part?.begin?.valueOf?.(),
    hap?.begin,
  ];
  for (const value of candidates) {
    const number = Number(value);
    if (Number.isFinite(number)) {
      return number;
    }
  }
  return 0;
}

/**
 * Return haps ordered by absolute onset, preserving source order on ties.
 *
 * Pure: the input array is not mutated and hap objects are reused. Voice order
 * is preserved when two haps share an onset, so coloured notes still precede
 * their colourless drum counterparts on a stack.
 *
 * @param {OrderedHap[]} haps - Haps to order.
 * @returns {OrderedHap[]} New chronologically ordered array.
 */
export function sortHapsByOnset(haps) {
  return haps
    .map((hap, index) => ({ hap, index, onset: onset_of(hap) }))
    .sort((a, b) => a.onset - b.onset || a.index - b.index)
    .map((entry) => entry.hap);
}
