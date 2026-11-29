import { run } from './harness.mjs';
import protocolTests from './protocol.test.mjs';
import engineTests from './engine.test.mjs';
import visualTests from './visual.test.mjs';
import metricsTests from './metrics.test.mjs';

const suites = {
  protocol: protocolTests,
  engine: engineTests,
  visual: visualTests,
  metrics: metricsTests,
};

const selected = process.env.STRDL_HELPER_TESTS;
const names = selected
  ? selected.split(',').map((name) => name.trim()).filter((name) => name.length > 0)
  : Object.keys(suites);

for (const name of names) {
  if (!Object.hasOwn(suites, name)) {
    throw new Error(`unknown helper test suite: ${name}`);
  }
}

await run(names.flatMap((name) => suites[name]));
