/**
 * Minimal deterministic runner for the helper test suites.
 *
 * Consumes the array-of-spec export shape used by `tests/helper/*.test.mjs`:
 * each entry supplies a `name` and an `fn` returning a value or promise. This
 * is the runner role assigned to `tests/helper/harness.mjs` by the test tree in
 * `docs/PLUGIN_SKELETON.md`; the specs it drives cover that document's
 * protocol, session and visual contracts. It exports no runtime or transport
 * fakes — those are local to each spec — and starts no browser, LSP server or
 * network activity. Its machine-readable `STRDL_TEST_RESULT` line is what
 * `tests/helper/run.mjs` aggregates.
 *
 * @module tests.helper.harness
 */
const useColor = !process.env.NO_COLOR && !process.env.STRDL_NO_COLOR;

/**
 * Wrap text in an ANSI colour escape when colour output is enabled.
 *
 * Colour is decided once at module load: `NO_COLOR` or `STRDL_NO_COLOR`
 * disables it, in which case the original text is returned so captured logs
 * stay plain.
 *
 * @param {number} code - ANSI SGR colour code.
 * @param {string} text - Text to wrap.
 * @returns {string} Coloured text, or `text` unchanged when colour is disabled.
 */
function paint(code, text) {
  return useColor ? `\u001b[${code}m${text}\u001b[0m` : text;
}

/**
 * Render a thrown value as a human-readable error detail.
 *
 * Error instances contribute their stack (falling back to the message); other
 * values are stringified. Callers take the first line for the compact failure
 * record and print the full detail beneath it.
 *
 * @param {unknown} error - Caught value to describe.
 * @returns {string} Stack, message or `String(error)`.
 */
function describeError(error) {
  if (error instanceof Error) {
    return error.stack || error.message;
  }
  return String(error);
}

/**
 * Execute local test specs in order and report their results on stdout.
 *
 * Awaiting each `entry.fn()` sequentially keeps output deterministic. A
 * failure emits a `STRDL_TEST_FAIL <name> :: <first line>` record plus the full
 * detail; a summary and a `STRDL_TEST_RESULT passed=.. failed=.. total=..` line
 * follow. Spec failures never throw out of this function, but set
 * `process.exitCode = 1` when any spec failed.
 *
 * @param {Array<{name: string, fn: Callable}>} tests - Ordered specs to run.
 * @returns {Promise<void>} Resolves after all specs and summary lines are
 *   written.
 */
export async function run(tests) {
  let passed = 0;
  let failed = 0;
  const failures = [];

  for (const entry of tests) {
    try {
      await entry.fn();
      passed += 1;
      process.stdout.write(`${paint(32, 'PASS')}  ${entry.name}\n`);
    } catch (error) {
      failed += 1;
      const detail = describeError(error);
      failures.push(`STRDL_TEST_FAIL ${entry.name} :: ${detail.split('\n')[0]}`);
      process.stdout.write(`${paint(31, 'FAIL')}  ${entry.name}\n`);
      for (const line of detail.split('\n')) {
        process.stdout.write(`  ${line}\n`);
      }
    }
  }

  const total = passed + failed;
  const summaryLabel = paint(1, 'Summary');
  const passedLabel = paint(32, `${passed} passed`);
  const failedLabel = failed > 0 ? paint(31, `${failed} failed`) : `${failed} failed`;
  process.stdout.write(`\n${summaryLabel}: ${passedLabel}, ${failedLabel}, ${total} total checks\n`);
  process.stdout.write(`STRDL_TEST_RESULT passed=${passed} failed=${failed} total=${total}\n`);

  if (failed > 0) {
    process.exitCode = 1;
  }
}
