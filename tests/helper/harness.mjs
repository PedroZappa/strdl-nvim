const useColor = !process.env.NO_COLOR && !process.env.STRDL_NO_COLOR;

function paint(code, text) {
  return useColor ? `\u001b[${code}m${text}\u001b[0m` : text;
}

function describeError(error) {
  if (error instanceof Error) {
    return error.stack || error.message;
  }
  return String(error);
}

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
