/**
 * Deterministic specs for `print()` / `_print()` log bridging helpers.
 *
 * Verifies `%c` normalisation, structured `strudel.log` payloads, the
 * DOM-shaped sink used by upstream `et()`, and bounded widget ids. No browser,
 * audio runtime or network is involved.
 *
 * @module tests.helper.print-sink
 */
import assert from 'node:assert/strict';
import {
  MAX_PRINT_IDS,
  MAX_PRINT_LINES,
  MAX_PRINT_LINE_LENGTH,
  PRINT_LOG_CODE,
  createPrintSink,
  normalizePrintLine,
  printLogDetail,
  printWidgetKey,
} from '../../runtime-helper/public/print-sink.mjs';

export default [
  {
    name: 'normalizePrintLine strips the logger CSS prefix and bounds length',
    fn() {
      assert.equal(normalizePrintLine([
        '%c[print(line:1)] 0:00:00: c4', 'background-color: black;color:white',
      ]), '[print(line:1)] 0:00:00: c4');
      assert.equal(normalizePrintLine(['plain', 'line']), 'plain line');
      const long = normalizePrintLine(['%c' + 'x'.repeat(2000), 'css']);
      assert.equal(long.length, MAX_PRINT_LINE_LENGTH);
    },
  },
  {
    name: 'printLogDetail attaches the structured code and bounds widget keys',
    fn() {
      const detail = printLogDetail('[print(line:2)] note: c4', 'print:3');
      assert.equal(detail.level, 'info');
      assert.equal(detail.message, '[print(line:2)] note: c4');
      assert.equal(detail.data.code, PRINT_LOG_CODE);
      assert.equal(detail.data.widget_key, 'print:3');
      assert.equal(printLogDetail('hi').data.widget_key, undefined);
      assert.ok(String(printLogDetail('hi', 'k'.repeat(200)).data.widget_key).length <= 64);
    },
  },
  {
    name: 'createPrintSink emits lines and enforces the retained line cap',
    fn() {
      /** @type {string[]} */
      const emitted = [];
      const sink = createPrintSink((line) => emitted.push(line), 3);
      sink.follow = true;
      assert.equal(sink.childElementCount, 0);
      for (let index = 1; index <= 5; index += 1) {
        const child = { textContent: `line ${index}` };
        assert.equal(sink.appendChild(child), child);
      }
      assert.deepEqual(emitted, ['line 1', 'line 2', 'line 3'],
        'emission count matches the bounded line cap');
      assert.equal(sink.childElementCount, 3);
      sink.removeChild({});
      assert.equal(sink.childElementCount, 2);
      sink.replaceChildren();
      assert.equal(sink.childElementCount, 0);
      assert.equal(createPrintSink(() => {}).childElementCount, 0);
      assert.equal(MAX_PRINT_LINES, 500);
    },
  },
  {
    name: 'printWidgetKey stays bounded across long sessions',
    fn() {
      assert.equal(printWidgetKey(0), 'print:1');
      assert.equal(printWidgetKey(MAX_PRINT_IDS), 'print:1');
      assert.equal(printWidgetKey(MAX_PRINT_IDS - 1), `print:${MAX_PRINT_IDS}`);
      assert.equal(printWidgetKey(NaN), 'print:1');
    },
  },
];
