/**
 * Decide which pattern-event hap should light its source token at one poll.
 *
 * The hidden page polls `pattern_events` at `visual.image.fps` (12 by default),
 * while a fast 36-note pattern gives each note only ~56 ms at Strudel's default
 * cps. Sampling `hap.isActive(time)` alone misses notes whose whole window falls
 * between two polls, which made the last note of a long pattern light up only
 * intermittently. A hap is current when it is sounding now or when its onset
 * happened since the previous poll, so every note gets at least one highlight
 * frame without extra polling or event traffic.
 *
 * Pure and dependency-free so the deterministic gate can check the boundary
 * cases without a browser or timer.
 *
 * @module strdl-helper/public/active-onset
 */

/**
 * Minimal hap shape used for source highlighting.
 *
 * @typedef {object} OnsetHap
 * @property {unknown} begin - Sounding start, coerced to a number.
 * @property {unknown} end - Sounding end, coerced to a number.
 * @property {unknown} active - Whether the hap is currently sounding.
 * @property {unknown} hasOnset - Whether the hap reported an onset.
 */

/**
 * Report whether a hap should light its source token at this poll.
 *
 * Non-finite times, malformed boundaries and unknown previous times yield
 * false: the first poll after an evaluation only marks haps already sounding.
 * An onset strictly after the previous time and at or before the current time
 * counts as current even when the note has already ended; a sounding hap with
 * no onset (a sustained fragment) stays current while it is active.
 *
 * @param {OnsetHap|null} event - Event-like hap with `begin`, `end`, `active`
 *   and `hasOnset` fields.
 * @param {number} time - Current scheduler time in cycles.
 * @param {number|null} previousTime - Time of the previous event poll.
 * @returns {boolean} True when the hap should carry the source highlight.
 */
export function isSourceCurrent(event, time, previousTime) {
  if (!event || !Number.isFinite(time)) return false;
  const begin = Number(event.begin);
  const end = Number(event.end);
  if (!Number.isFinite(begin) || !Number.isFinite(end)) return false;
  if (event.active === true && begin <= time && time < end) return true;
  if (previousTime === null || !Number.isFinite(previousTime)) return false;
  return event.hasOnset === true && begin > previousTime && begin <= time;
}
