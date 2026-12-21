/**
 * Deterministic gating specs for PNG visibility inspection.
 *
 * Builds tiny in-memory PNGs and checks that a fully transparent WebGL-style
 * capture is rejected while visible colour is accepted. No browser, image
 * library or network is involved.
 *
 * @module tests.helper.png-pixels
 */
import assert from 'node:assert/strict';
import { deflateSync } from 'node:zlib';
import { pngHasVisiblePixels } from './png-pixels.mjs';

/**
 * PNG file signature.
 */
const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Precomputed CRC-32 lookup table.
 */
const TABLE = Array.from({ length: 256 }, (_, n) => {
  let crc = n;
  for (let bit = 0; bit < 8; bit += 1) {
    crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : (crc >>> 1) >>> 0;
  }
  return crc;
});

/**
 * Compute CRC-32 of a buffer.
 *
 * @param {Buffer} value - Bytes to checksum.
 * @returns {number} Unsigned checksum.
 * @private
 */
function crc32(value) {
  let crc = 0xffffffff;
  for (const byte of value) {
    crc = (TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

/**
 * Assemble one PNG chunk.
 *
 * @param {string} type - Four-character chunk type.
 * @param {Buffer} data - Chunk payload.
 * @returns {Buffer} Serialized chunk.
 * @private
 */
function chunk(type, data) {
  const name = Buffer.from(type, 'ascii');
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const checksum = Buffer.alloc(4);
  checksum.writeUInt32BE(crc32(Buffer.concat([name, data])));
  return Buffer.concat([length, name, data, checksum]);
}

/**
 * Build a one-row PNG from raw filtered row bytes.
 *
 * @param {number} width - Pixel width.
 * @param {number} colorType - PNG colour type.
 * @param {Buffer} row - Filter byte plus pixel bytes.
 * @returns {Buffer} Complete PNG bytes.
 * @private
 */
function makePng(width, colorType, row) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(1, 4);
  ihdr[8] = 8;
  ihdr[9] = colorType;
  return Buffer.concat([
    SIGNATURE,
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(row)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

export default [
  {
    name: 'a fully transparent PNG has no visible pixels',
    fn() {
      const blank = makePng(2, 6, Buffer.from([0, 0, 0, 0, 0, 0, 0, 0, 0]));
      assert.equal(pngHasVisiblePixels(blank), false, 'zero RGBA pixels are invisible');
      const hidden = makePng(1, 6, Buffer.from([0, 255, 0, 0, 0]));
      assert.equal(pngHasVisiblePixels(hidden), false,
        'non-zero colour with zero alpha is still invisible');
    },
  },
  {
    name: 'visible colour and alpha are detected',
    fn() {
      const gray = makePng(2, 0, Buffer.from([0, 0, 255]));
      assert.equal(pngHasVisiblePixels(gray), true, 'opaque grey pixel is visible');
      const alpha = makePng(1, 6, Buffer.from([0, 0, 0, 0, 255]));
      assert.equal(pngHasVisiblePixels(alpha), true, 'opaque pixel counts even without colour');
    },
  },
  {
    name: 'malformed and unsupported PNGs are rejected',
    fn() {
      assert.equal(pngHasVisiblePixels(Buffer.from('not a png')), false);
      assert.equal(pngHasVisiblePixels(Buffer.alloc(0)), false);
      const badDepth = makePng(1, 0, Buffer.from([0, 255]));
      badDepth[24] = 16;
      assert.equal(pngHasVisiblePixels(badDepth), false, 'unsupported bit depth is rejected');
    },
  },
];
