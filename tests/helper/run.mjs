import { run } from './harness.mjs';
import protocolTests from './protocol.test.mjs';
import engineTests from './engine.test.mjs';
import visualTests from './visual.test.mjs';

await run([...protocolTests, ...engineTests, ...visualTests]);
