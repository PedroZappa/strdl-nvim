/**
 * Pure silence detection for analyser-backed inline widgets.
 *
 * Upstream `scope()` installs its own draw loop, so the hidden page paints a
 * baseline frame when analyser data is missing, empty or effectively zero.
 * The samples classified here come from the browser-injected engine's
 * `getAnalyzerData` call and decide whether the `_scope` / `_spectrum` inline
 * visual renders real data or its baseline. Keeping the decision pure lets the
 * deterministic gate exercise it without a browser.
 *
 * @module strdl-helper/public/analyser-silence
 */
// Silence detection for analyser-backed inline widgets. Upstream scope()
// installs its own draw loop, so the hidden page paints a baseline frame when
// the analyser data is missing, empty or effectively zero.
/**
 * Sampling configuration shared by analyserSilent().
 *
 * THRESHOLD is the magnitude above which a finite sample counts as signal.
 * SAMPLE_POINTS caps how many positions are visited in a long buffer so the
 * check stays cheap on large Float32Arrays.
 */
const THRESHOLD = 0.002;
/**
 * Maximum number of positions inspected in one analyser sample buffer.
 */
const SAMPLE_POINTS = 64;

/**
 * Report whether analyser samples are effectively zero.
 *
 * Samples are visited at a stride derived from SAMPLE_POINTS, so a long buffer
 * is checked at up to 64 evenly spaced positions instead of in full. A single
 * finite sample whose magnitude exceeds THRESHOLD is enough to report signal;
 * non-finite samples never count as signal. Missing, non-indexed or empty input
 * is treated as silent.
 *
 * @param {any} data - Indexed sample values (for example a Float32Array from
 *   `getAnalyzerData`), or a nil/missing value.
 * @returns {boolean} True when the data is missing, empty, non-finite at every
 *   sampled position, or below the sampled threshold; false once any sampled
 *   magnitude exceeds it.
 * @note Sampling is deliberately sparse, so a short spike between sampled
 *   positions is not detected.
 */
export function analyserSilent(data) {
  if (!data || typeof data.length !== 'number' || data.length === 0) {
    return true;
  }
  const step = Math.max(1, Math.floor(data.length / SAMPLE_POINTS));
  for (let index = 0; index < data.length; index += step) {
    const value = Number(data[index]);
    if (Number.isFinite(value) && Math.abs(value) > THRESHOLD) {
      return false;
    }
  }
  return true;
}
