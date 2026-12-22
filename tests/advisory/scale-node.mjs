/**
 * Advisory-only Node scale benchmark for logical-source masking; never a CI gate.
 *
 * Measures `logicalStatements` and `findCalls` against repeatable 6780-line and
 * 57 KB / 1150-line synthetic Strudel buffers. Run through `make perf-scale`.
 * @module tests.advisory.scale-node
 */

import { findCalls, logicalStatements } from '../../runtime-helper/public/logical-source.mjs';

const METHODS = ['_pianoroll', '_punchcard', '_spiral', '_scope',
  '_pitchwheel', '_spectrum', '_animate'];

/**
 * Build a repeatable synthetic Strudel composition.
 *
 * @param {number} count - Number of lines to generate.
 * @returns {string} Joined source text.
 */
function makeSource(count) {
  const lines = [];
  for (let index = 1; index <= count; index++) {
    const mod = index % 23;
    if (mod === 0) {
      lines.push(`$: d${index} note("<bd sd [hh cp]>").gain(0.7).slow(2)`);
    } else if (mod === 7) {
      lines.push(`const pat${index} = note("c4 e4 g4").lpf(800)`);
    } else {
      lines.push(`  note("bd hh [~ sd]").degradeBy(0.1) -- line ${index}`);
    }
  }
  return lines.join('\n');
}

/**
 * Report median and p95 duration over repeated runs.
 *
 * @param {string} label - Human-readable workload name.
 * @param {Callable} action - Workload to time.
 * @returns {void} Nothing; prints one advisory line.
 */
function measure(label, action) {
  const samples = [];
  for (let run = 0; run < 20; run++) {
    const started = performance.now();
    action();
    samples.push(performance.now() - started);
  }
  samples.sort((a, b) => a - b);
  const median = samples[Math.floor(samples.length * 0.5)];
  const p95 = samples[Math.min(samples.length - 1, Math.ceil(samples.length * 0.95))];
  console.log(`SCALE-NODE ${label}: n=${samples.length} median=${median.toFixed(3)} p95=${p95.toFixed(3)} ms`);
}

/** @type {Array<[string, number]>} */
const WORKLOADS = [['6780 lines', 6780], ['1150 lines / 57KB', 1150]];

for (const [name, count] of WORKLOADS) {
  const source = makeSource(count);
  measure(`logicalStatements(${name})`, () => logicalStatements(source));
  measure(`findCalls(${name}, ${METHODS.length} methods)`,
    () => findCalls(source, METHODS));
}
