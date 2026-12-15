/**
 * Select the mini-notation source range for one pattern event.
 *
 * Strudel attaches a `locations` list to each hap. Every chained method that
 * owns a source literal can contribute a range, so `.color("cyan")` can appear
 * before the mini-notation range and a naive `locations[0]` highlights the
 * colour argument instead of the note being played. Mini-notation leaves are
 * the narrowest ranges in that list, while control arguments are wider; when
 * the transpiler's `miniLocations` are available they are preferred, otherwise
 * the narrowest range wins. Ties choose the earliest range. Pure and
 * dependency-free so the deterministic gate can check it without a browser.
 *
 * @module strdl-helper/public/mini-location
 */

/**
 * Cap the number of mini-notation ranges kept in the lookup set.
 */
export const MAX_MINI_LOCATIONS = 512;

/**
 * Build the set key for a source range.
 *
 * @param {object|number[]} range - `{ start, end }` or `[start, end]` pair.
 * @returns {string|null} Colon-joined key, or null for an unusable range.
 * @private
 */
function key_for(range) {
  if (Array.isArray(range)) {
    if (!Number.isFinite(range[0]) || !Number.isFinite(range[1])) return null;
    return `${range[0]}:${range[1]}`;
  }
  if (range && Number.isFinite(range.start) && Number.isFinite(range.end)) {
    return `${range.start}:${range.end}`;
  }
  return null;
}

/**
 * Pick the hap location that belongs to a mini-notation literal.
 *
 * Returns the first matching mini location when `miniLocations` are given.
 * Without them, chooses the narrowest usable hap location so a `.color()` or
 * `.gain()` argument cannot mask the note token; ties choose the earliest
 * range, mirroring the REPL's smallest-whole.begin rule. Returns null when the
 * hap has no usable location. Does not mutate either input.
 *
 * @param {Array<{start: number, end: number}>|null} locations - Hap source locations.
 * @param {Array<number[]>|null} miniLocations - Transpiler mini-notation ranges.
 * @returns {object|null} The chosen `{ start, end }` location, or null.
 */
export function selectMiniLocation(locations, miniLocations) {
  if (!Array.isArray(locations) || locations.length === 0) return null;
  const candidates = locations.filter((range) => key_for(range) !== null);
  if (candidates.length === 0) return null;
  if (!Array.isArray(miniLocations) || miniLocations.length === 0) {
    return candidates.reduce((best, range) => {
      const width = range.end - range.start;
      const bestWidth = best.end - best.start;
      return width < bestWidth || (width === bestWidth && range.start < best.start)
        ? range : best;
    }, candidates[0]);
  }
  const mini = new Set();
  for (const range of miniLocations.slice(0, MAX_MINI_LOCATIONS)) {
    const key = key_for(range);
    if (key !== null) mini.add(key);
  }
  return candidates.find((range) => mini.has(key_for(range))) || candidates[0];
}
