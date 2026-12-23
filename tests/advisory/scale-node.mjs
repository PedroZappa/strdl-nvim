/**
 * Advisory-only Node scale benchmark for logical-source masking; never a CI gate.
 *
 * Measures `logicalStatements` and `findCalls` against repeatable 6780-line and
 * 57 KB / 1150-line synthetic Strudel buffers. Run through `make perf-scale`.
 * @module tests.advisory.scale-node
 */

import { unlinkSync } from 'node:fs';
import { deflateSync } from 'node:zlib';
import { findCalls, logicalStatements } from '../../runtime-helper/public/logical-source.mjs';
import { writeTempPng } from '../../runtime-helper/tmp_png.mjs';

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

/**
 * Build one CRC-protected PNG chunk.
 *
 * @param {string} type - Four-character chunk type.
 * @param {Buffer} data - Chunk payload.
 * @returns {Buffer} Complete PNG chunk bytes.
 */
function pngChunk(type, data) {
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const out = Buffer.alloc(12 + data.length);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  const crcTable = [];
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    crcTable[n] = c >>> 0;
  }
  let crc = 0xffffffff;
  for (const byte of body) crc = crcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  out.writeUInt32BE((crc ^ 0xffffffff) >>> 0, 4 + body.length);
  return out;
}

/**
 * Build a valid synthetic 960x540 PNG for full-window frame timing.
 *
 * @returns {Buffer} PNG bytes with the ADR-0068 full-window dimensions.
 */
function fullWindowPng() {
  const width = 960;
  const height = 540;
  const chunk = pngChunk;
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const raw = Buffer.alloc(height * (1 + width * 4));
  for (let row = 0; row < height; row++) raw[row * (1 + width * 4)] = 0;
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

const pngBytes = fullWindowPng();
measure('fullWindow 960x540 temp write + envelope JSON', () => {
  const file = writeTempPng(pngBytes, { prefix: 'strdl-scale-full-window' });
  const envelope = JSON.stringify({
    version: 'strdl/1', event: 'visual_image',
    params: {
      path: file, widget_type: 'pianoroll', widget_key: 'pianoroll:background',
      width: 960, height: 540, source: 'canvas', presentation: 'background', seq: 1,
    },
  });
  unlinkSync(file);
  return envelope;
});
