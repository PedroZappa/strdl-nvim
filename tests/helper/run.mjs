import { run } from './harness.mjs';
import protocolTests from './protocol.test.mjs';
import engineTests from './engine.test.mjs';
import logicalSourceTests from './logical-source.test.mjs';
import pianorollWindowTests from './pianoroll-window.test.mjs';
import pianorollParityTests from './pianoroll-parity.test.mjs';
import punchcardOptionsTests from './punchcard-options.test.mjs';
import punchcardParityTests from './punchcard-parity.test.mjs';
import scopeFrameTests from './scope-frame.test.mjs';
import scopeParityTests from './scope-parity.test.mjs';
import spectrumFrameTests from './spectrum-frame.test.mjs';
import spectrumParityTests from './spectrum-parity.test.mjs';
import spiralOptionsTests from './spiral-options.test.mjs';
import spiralParityTests from './spiral-parity.test.mjs';
import sourceOffsetMapTests from './source-offset-map.test.mjs';
import eventsTests from './events.test.mjs';
import visualTests from './visual.test.mjs';
import metricsTests from './metrics.test.mjs';
import ioTests from './io.test.mjs';
import referenceTests from './reference.test.mjs';
import visualMatrixTests from './visual-matrix.test.mjs';
import sidebarManualTests from './sidebar-manual.test.mjs';

const suites = {
  protocol: protocolTests,
  engine: engineTests,
  'logical-source': logicalSourceTests,
  'pianoroll-window': pianorollWindowTests,
  'pianoroll-parity': pianorollParityTests,
  'punchcard-options': punchcardOptionsTests,
  'punchcard-parity': punchcardParityTests,
  'scope-frame': scopeFrameTests,
  'scope-parity': scopeParityTests,
  'spectrum-frame': spectrumFrameTests,
  'spectrum-parity': spectrumParityTests,
  'spiral-options': spiralOptionsTests,
  'spiral-parity': spiralParityTests,
  'source-offset-map': sourceOffsetMapTests,
  events: eventsTests,
  visual: visualTests,
  metrics: metricsTests,
  io: ioTests,
  reference: referenceTests,
  'visual-matrix': visualMatrixTests,
  'sidebar-manual': sidebarManualTests,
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
