/**
 * Pure helpers for routing upstream `print()` / `_print()` output into logs.
 *
 * `@strudel/draw@1.4.0`'s `print` has two paths: without `el` it calls
 * `@strudel/pattern`'s `logger`, which emits `console.log('%c...', css)`; with
 * `el` it appends `<div>` lines to a DOM sink (`et`). Neither path may create
 * a managed window or text canvas in strdl.nvim, so this module provides a
 * bounded DOM-shaped sink and a `%c` line normalizer that feed `strudel.log`
 * events (`:StrdlLogs`). Dependency-free so the deterministic gate can check
 * the contract without a browser (R-132).
 *
 * @module strdl-helper/public/print-sink
 */

/** Structured log code attached to forwarded print lines. */
export const PRINT_LOG_CODE = 'strdl_print';
/** Upstream default maximum number of retained `_print` lines. */
export const MAX_PRINT_LINES = 500;
/** Maximum characters kept from one emitted print line. */
export const MAX_PRINT_LINE_LENGTH = 512;
/** Maximum number of distinct bounded sink ids. */
export const MAX_PRINT_IDS = 1024;

/**
 * Strip the `@strudel/pattern` logger CSS prefix and bound one line.
 *
 * Falls back to joining all parts as plain text when no `%c` prefix is present.
 * Trailing CSS format strings passed to `console.log` are ignored.
 *
 * @param {Array<unknown>} parts - Arguments passed to `console.log`.
 * @returns {string} Normalized, bounded single line.
 */
export function normalizePrintLine(parts) {
  const values = Array.isArray(parts) ? parts.slice(0, 16) : [];
  const first = typeof values[0] === 'string' ? values[0] : '';
  const styled = first.startsWith('%c');
  const head = styled ? first.slice(2) : first;
  const rest = styled ? values.slice(1).filter((part) =>
    !(typeof part === 'string'
      && /^(background-color|color|border-radius|font|padding)\s*:/i.test(part.trim()))) : values.slice(1);
  return [head, ...rest].map((part) => String(part)).join(' ')
    .replace(/\s+/g, ' ').trim().slice(0, MAX_PRINT_LINE_LENGTH);
}

/**
 * Build a bounded `strudel.log` detail payload for one print line.
 *
 * @param {string} line - Normalized line text.
 * @param {string} [widgetKey] - Optional bounded widget id for `_print`.
 * @returns {{level: string, message: string, data: Record<string, unknown>}} Event detail.
 */
export function printLogDetail(line, widgetKey) {
  /** @type {Record<string, unknown>} */
  const data = {
    code: PRINT_LOG_CODE,
    ...(typeof widgetKey === 'string' && widgetKey !== ''
      ? { widget_key: widgetKey.slice(0, 64) } : {}),
  };
  return {
    level: 'info',
    message: String(line).slice(0, MAX_PRINT_LINE_LENGTH),
    data,
  };
}

/**
 * Minimal DOM-shaped sink accepted by upstream `Pattern#print`.
 *
 * @typedef {object} PrintSink
 * @property {Record<string, unknown>} style - Unused style bag.
 * @property {boolean} follow - Upstream auto-scroll flag.
 * @property {number} scrollTop - Upstream scroll offset.
 * @property {number} clientHeight - Bounded viewport height.
 * @property {number} scrollHeight - Derived scroll height.
 * @property {number} childElementCount - Retained line count.
 * @property {function(object): object} appendChild - Emit one line.
 * @property {function(object): object} removeChild - Drop one line.
 * @property {function(): void} replaceChildren - Clear retained lines.
 */

/**
 * Create a DOM-shaped sink compatible with upstream `et()`.
 *
 * Only `textContent`, `appendChild`, `removeChild`, `childElementCount`,
 * `follow`, `scrollTop`, `scrollHeight`, `clientHeight` and `style` are
 * implemented; no DOM node is created. Each appended child's `textContent` is
 * emitted through `emitLine`, and retained line count stays within `maxLines`.
 *
 * @param {function(string): void} emitLine - Sink for each normalized line.
 * @param {number} [maxLines=MAX_PRINT_LINES] - Maximum retained lines.
 * @returns {PrintSink} Minimal DOM-shaped sink accepted by `Pattern#print`.
 */
export function createPrintSink(emitLine, maxLines = MAX_PRINT_LINES) {
  const limit = Math.max(1, Math.min(5000, Math.floor(Number(maxLines) || MAX_PRINT_LINES)));
  let count = 0;
  let emitted = 0;
  return {
    style: {},
    follow: true,
    scrollTop: 0,
    clientHeight: 100,
    get scrollHeight() { return count * 14; },
    get childElementCount() { return count; },
    /**
     * Consume one upstream `<div>` line and enforce the line cap.
     *
     * @param {{textContent?: unknown}} child - Upstream line element.
     * @returns {object} The same child, as `Node.appendChild` would.
     */
    appendChild(child) {
      const text = String(child?.textContent ?? '')
        .replace(/\s+/g, ' ').trim().slice(0, MAX_PRINT_LINE_LENGTH);
      if (text !== '' && emitted < limit) {
        emitted += 1;
        emitLine(text);
      }
      count += 1;
      while (count > limit) count -= 1;
      return child;
    },
    /**
     * Decrement the retained line count when upstream trims old lines.
     *
     * @param {object} child - Upstream line element being removed.
     * @returns {object} The same child, as `Node.removeChild` would.
     */
    removeChild(child) {
      count = Math.max(0, count - 1);
      return child;
    },
    /**
     * Reset the retained line count when upstream clears the sink.
     *
     * @returns {void} No return value.
     */
    replaceChildren() {
      count = 0;
    },
  };
}

/**
 * Build a bounded per-call `_print` widget id.
 *
 * @param {number} sequence - Monotonic counter value.
 * @returns {string} Stable bounded id such as `print:1`.
 */
export function printWidgetKey(sequence) {
  const index = Math.abs(Math.floor(Number(sequence) || 0)) % MAX_PRINT_IDS;
  return `print:${index + 1}`;
}
