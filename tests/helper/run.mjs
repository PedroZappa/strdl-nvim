import { run } from './harness.mjs';
import protocolTests from './protocol.test.mjs';
import engineTests from './engine.test.mjs';

await run([...protocolTests, ...engineTests]);
