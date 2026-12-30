/**
 * Select the mini-notation source range for one pattern event.
 *
 * Strudel attaches a `locations` list to each hap. Every chained method that
 * owns a source literal can contribute a range, so `.color("cyan")` can appear
 * before the mini-notation range and a naive `locations[0]` highlights the
 * colour argument instead of the note being played. Mini-notation leaves are
 * the narrowest ranges in that list, while control arguments are wider; when
 * the transpiler's `miniLocations` are available they are preferred, otherwise
 * the narrowest range wins. A width-one repeat count such as the `2` in `*2`
 * can also be narrower than a note token, so callers should pass the REPL's
 * mini ranges whenever they exist. A chained `.s("...")` / `.sound("...")`
 * argument selects a synth while a primary `s("...")` or chained `.n("...")`
 * supplies the sounding mini-notation notes; the note range wins when both are
 * present. Ties choose the earliest range. Pure and dependency-free so the
 * deterministic gate can check it without a browser.
 *
 * @module strdl-helper/public/mini-location
 */

/**
 * A half-open source range, in absolute text offsets.
 *
 * @typedef {object} SourceRange
 * @property {number} start - Inclusive start offset.
 * @property {number} end - Exclusive end offset.
 */

/**
 * Cap the number of mini-notation ranges kept in the lookup set.
 */
export const MAX_MINI_LOCATIONS = 512;

/**
 * Check whether a source range spells a supplied label.
 *
 * @param {SourceRange|number[]} range - Candidate source range.
 * @param {string} source - Source text indexed by the range.
 * @param {string} label - Note or synth label to match.
 * @returns {boolean} True when the range text contains the label.
 * @private
 */
function range_matches(range, source, label) {
  const start = Array.isArray(range) ? range[0] : range.start;
  const end = Array.isArray(range) ? range[1] : range.end;
  if (!Number.isFinite(start) || !Number.isFinite(end) || label === '') return false;
  const text = source.slice(start, end);
  return text === label || text.includes(label);
}

/**
 * Build the set key for a source range.
 *
 * @param {SourceRange|number[]} range - `{ start, end }` or `[start, end]` pair.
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
 * Both note tokens and sample names can appear in that set, so `options.source`
 * and `options.label` let the caller prefer the range spelling the hap's note
 * or sample over a nearby repeat count or `.s("...")` argument. Without them,
 * a narrowest-width fallback is used; ties choose the earliest range, mirroring
 * the REPL's smallest-whole.begin rule. Bare numeric ranges (repeat counts and
 * injected analyser ids such as `_scope(1)`) are skipped when a named token is
 * available. Returns null when the hap has no usable location. Does not mutate
 * any input.
 *
 * @param {Array<{start: number, end: number}>|null} locations - Hap source locations.
 * @param {Array<number[]>|null} miniLocations - Transpiler mini-notation ranges.
 * @param {object} [options={}] Optional matching hints.
 * @param {string} [options.source] Generated source text indexed by the ranges.
 * @param {string} [options.label] Hap note or sample label to match in that text.
 * @returns {SourceRange|null|undefined} The chosen `{ start, end }` location,
 *   or a nil value when no range is usable.
 */
export function selectMiniLocation(locations, miniLocations, options = {}) {
  if (!Array.isArray(locations) || locations.length === 0) return null;
  const candidates = locations.filter((range) => key_for(range) !== null);
  if (candidates.length === 0) return null;
  const hints = options && typeof options === 'object' ? options : {};
  /**
   * Label a range for debug output.
   * @param {SourceRange} range - Candidate source range.
   * @returns {boolean} True when the range has source and label hints.
   */
  const labelled = (range) => typeof hints.source === 'string'
    && typeof hints.label === 'string'
    && range_matches(range, hints.source, hints.label);
  /**
   * Read the source text of a range.
   * @param {SourceRange} range - Candidate source range.
   * @returns {string} Matched source text, or an empty string.
   */
  const text_of = (range) => typeof hints.source === 'string'
    ? hints.source.slice(range.start, range.end) : '';
  // Bare numbers are repeat counts or injected analyser ids (for example the
  // `1` added to `_scope()`), never the sounding note token. Prefer a token
  // whose text is not numeric before falling back to the narrowest range.
  /**
   * Check whether a range spells a numeric token.
   * @param {SourceRange} range - Candidate source range.
   * @returns {boolean} True for a numeric token.
   */
  const numeric = (range) => /^-?\d+(?:\.\d+)?$/.test(text_of(range).trim());
  /**
   * Find the first named token in a pool.
   * @param {SourceRange[]} pool - Candidate ranges.
   * @returns {SourceRange|undefined} First non-numeric range, if any.
   */
  const named = (pool) => pool.find((range) => text_of(range) !== '' && !numeric(range));
  /**
   * Find the narrowest range in a pool.
   * @param {SourceRange[]} pool - Candidate ranges.
   * @returns {SourceRange|undefined} Narrowest range, if any.
   */
  const narrowest = (pool) => pool.reduce((best, range) => {
    const width = range.end - range.start;
    const bestWidth = best.end - best.start;
    return width < bestWidth || (width === bestWidth && range.start < best.start)
      ? range : best;
  }, pool[0]);
  /**
   * Check whether a range is the argument of a chained method call.
   *
   * Detection uses only the text before the range, so a primary `s("bd")` is
   * not mistaken for a chained `.s("sawtooth")`.
   *
   * @param {SourceRange} range - Candidate source range.
   * @param {string} method - Method name to match.
   * @returns {boolean} True when the range follows that chained method.
   * @private
   */
  const chained_argument = (range, method) => typeof hints.source === 'string'
    && new RegExp(`\\.${method}\\(\\s*["'\`]?[<[]?$`).test(
      hints.source.slice(0, range.start).trimEnd());
  /**
   * Select a range while preferring a primary `s(...)` or chained `.n(...)`
   * note pattern over a matched synth argument.
   *
   * @param {SourceRange[]} pool - Candidate ranges.
   * @param {boolean} [keepFirst=false] - Prefer the first pool entry over the
   *   narrowest range when no source hint can name a token.
   * @returns {SourceRange|undefined} Preferred range, if any.
   * @private
   */

  /**
   * Check whether a numeric token is a scale degree in mini-notation.
   *
   * Recognises degrees inside `<...>` and inside quoted mini-notation literals
   * such as `[- 0 - 4]*2` or `0 2 4 6`. Excludes repeat, speed, stretch and
   * euclidean counts such as `*2`, `@0.5` or `(3,8)`, which are numeric but
   * never the sounding note token.
   *
   * @param {SourceRange} range - Candidate source range.
   * @returns {boolean} True when the range spells a mini-notation degree.
   * @private
   */
  const scale_degree = (range) => {
    if (!numeric(range) || typeof hints.source !== 'string') return false;
    const source = hints.source;
    const before = source.slice(0, range.start);
    const after = source.slice(range.end);
    const in_angle = before.lastIndexOf('<') > before.lastIndexOf('>')
      && after.indexOf('>') !== -1;
    const quote = before.lastIndexOf('"');
    const close = after.indexOf('"');
    const literal = quote !== -1 && close !== -1
      ? source.slice(quote + 1, range.end + close) : '';
    const in_mini_literal = /^[\s\d~<>[,\]*.@-]+$/.test(literal)
      && /[\s~<>[,\].@-]/.test(literal);
    return (in_angle || in_mini_literal) && !/\*\s*$/.test(before)
      && !/^\s*[*(/@,!?]/.test(after);
  };

  /**
   * Select a range while preferring note or degree patterns over synth names.
   *
   * @param {SourceRange[]} pool - Candidate ranges.
   * @param {boolean} [keepFirst=false] - Prefer the first pool entry when no
   *   source hint names a token.
   * @returns {SourceRange|undefined} Preferred range, if any.
   * @private
   */
  const preferred = (pool, keepFirst = false) => {
    if (pool.length === 0) return undefined;
    const match = pool.find(labelled);
    if (match && chained_argument(match, '(?:s|sound)')) {
      const notes = pool.filter((range) => range !== match
        && (chained_argument(range, 'n')
          || scale_degree(range)
          || (typeof hints.source === 'string'
            && /(?:^|[^.\w])[sn]\([^)]*$/.test(hints.source.slice(0, range.start)))));
      if (notes.length > 0) {
        return notes.reduce((earliest, range) =>
          range.start < earliest.start ? range : earliest);
      }
    }
    if (!match) {
      const degree = pool.find(scale_degree);
      if (degree) return degree;
    }
    return match || named(pool) || (keepFirst ? pool[0] : undefined) || narrowest(pool);
  };
  // Voiced chords report a computed note label (for example "A3") that does not
  // spell any source token. Their hap locations carry the chord symbol, while
  // the first symbol can be a coarse `<C` range that snaps onto the exact
  // miniLocation token (for example Cmaj7 in a synthetic range fixture).
  // Exclude chained method arguments such as .s("sawtooth")
  // or .color("#ff0000").
  /**
   * Check whether source text spells a chord symbol such as `C7` or `Am7`.
   *
   * @param {string} text - Candidate range text.
   * @returns {boolean} True for a chord symbol, not a synth or mode word.
   * @private
   */
  const chord_symbol = (text) => /^[A-G][#b]?[A-Za-z0-9^+#-]*$/
    .test(text.trim().replace(/^<+/, ''));
  const sourceText = hints.source;
  if (typeof sourceText === 'string' && /\.voicing\s*\(/.test(sourceText)
    && !candidates.some(labelled)
    && candidates.some((range) => chord_symbol(text_of(range)))) {
    /** @type {Array<number[]|SourceRange>} */
    const mini = Array.isArray(miniLocations)
      ? miniLocations.filter((range) => key_for(range) !== null) : [];
    // A const voice binding (for example `const chordsVoice = "sine"`) is
    // not a chained argument, so filter to actual chord-symbol ranges before
    // snapping onto the miniLocation token in `chordsNotes`.
    const chordPool = candidates.filter((range) =>
      chord_symbol(text_of(range)) && !chained_argument(range, '[\\w$]+'));
    const direct = chordPool.find((range) =>
      !sourceText.slice(range.start, range.end).includes('<'));
    const chosen = direct || chordPool[0];
    if (chosen) {
      const snap = mini.find((range) =>
        (Array.isArray(range) ? range[0] : range.start) < chosen.end
        && (Array.isArray(range) ? range[1] : range.end) > chosen.start);
      return snap
        ? { start: Array.isArray(snap) ? snap[0] : snap.start,
          end: Array.isArray(snap) ? snap[1] : snap.end }
        : chosen;
    }
  }
  if (!Array.isArray(miniLocations) || miniLocations.length === 0) {
    return preferred(candidates) || narrowest(candidates);
  }
  const mini = new Set();
  for (const range of miniLocations.slice(0, MAX_MINI_LOCATIONS)) {
    const key = key_for(range);
    if (key !== null) mini.add(key);
  }
  const inMini = candidates.filter((range) => mini.has(key_for(range)));
  return preferred(inMini, true) || inMini[0] || narrowest(candidates);
}

/**
 * Select the source range spelling the sounding synth or sample name.
 *
 * Mirrors the Strudel REPL, which highlights the instrument token as well as
 * the sounding mini-notation token. Pure and dependency-free.
 *
 * @param {Array<{start: number, end: number}>|null} locations - Hap source locations.
 * @param {object} [options={}] Matching hints.
 * @param {string} [options.source] Source text indexed by the ranges.
 * @param {string} [options.label] Synth or sample label to match.
 * @returns {SourceRange|null} The matching range, or null when absent.
 */
export function selectVoiceLocation(locations, options = {}) {
  if (!Array.isArray(locations) || typeof options?.source !== 'string'
    || typeof options.label !== 'string' || options.label === '') {
    return null;
  }
  for (const range of locations) {
    if (key_for(range) !== null && range_matches(range, options.source, options.label)) {
      return { start: range.start, end: range.end };
    }
  }
  return null;
}
