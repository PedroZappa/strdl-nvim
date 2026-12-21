/**
 * Pure PNG pixel inspection for opt-in real-frame checks.
 *
 * Decodes 8-bit non-interlaced PNG rows and reports whether any pixel carries
 * visible colour or alpha. Used to reject a structurally valid but fully
 * transparent WebGL capture, which the existing PNG signature and byte-count
 * checks cannot detect. No image library, renderer or browser is involved.
 *
 * @module tests.helper.png-pixels
 */

import { inflateSync } from 'node:zlib';

/**
 * PNG file signature.
 */
const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Channel count by supported colour type.
 */
/** @type {Record<number, number>} */
const CHANNELS = Object.freeze({ 0: 1, 2: 3, 4: 2, 6: 4 });

/**
 * Report whether a PNG contains any pixel with visible colour or alpha.
 *
 * Returns false for malformed, unsupported or fully transparent images rather
 * than throwing, so an opt-in check can report a clear failure. Only 8-bit
 * non-interlaced colour types 0/2/4/6 are decoded; every filter type is
 * reconstructed before pixels are inspected.
 *
 * @param {Buffer} value - Candidate PNG bytes.
 * @returns {boolean} True when at least one pixel is visible.
 */
export function pngHasVisiblePixels(value) {
  if (!Buffer.isBuffer(value) || value.length < 8
    || !value.subarray(0, 8).equals(SIGNATURE)) {
    return false;
  }
  let offset = 8;
  let width = 0;
  let height = 0;
  let channels = 0;
  /** @type {Buffer[]} */
  const idat = [];
  while (offset + 12 <= value.length) {
    const length = value.readUInt32BE(offset);
    const type = value.toString('ascii', offset + 4, offset + 8);
    const dataStart = offset + 8;
    if (length > value.length - dataStart - 4) {
      return false;
    }
    const data = value.subarray(dataStart, dataStart + length);
    if (type === 'IHDR') {
      if (length !== 13) {
        return false;
      }
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      const depth = data[8];
      channels = CHANNELS[data[9]] || 0;
      if (depth !== 8 || channels === 0 || data[10] !== 0 || data[11] !== 0
        || data[12] !== 0 || width === 0 || height === 0) {
        return false;
      }
    } else if (type === 'IDAT') {
      idat.push(data);
    } else if (type === 'IEND') {
      break;
    }
    offset = dataStart + length + 4;
  }
  if (width === 0 || height === 0 || idat.length === 0) {
    return false;
  }
  let raw;
  try {
    raw = inflateSync(Buffer.concat(idat));
  } catch {
    return false;
  }
  const stride = width * channels;
  if (raw.length < height * (stride + 1)) {
    return false;
  }
  const rows = Buffer.alloc(height * stride);
  for (let y = 0; y < height; y += 1) {
    const filter = raw[y * (stride + 1)];
    if (filter > 4) {
      return false;
    }
    for (let x = 0; x < stride; x += 1) {
      const byte = raw[y * (stride + 1) + 1 + x];
      const left = x >= channels ? rows[y * stride + x - channels] : 0;
      const up = y > 0 ? rows[(y - 1) * stride + x] : 0;
      const upperLeft = x >= channels && y > 0
        ? rows[(y - 1) * stride + x - channels]
        : 0;
      let prediction = 0;
      if (filter === 1) {
        prediction = left;
      } else if (filter === 2) {
        prediction = up;
      } else if (filter === 3) {
        prediction = Math.floor((left + up) / 2);
      } else if (filter === 4) {
        const estimate = left + up - upperLeft;
        const leftDistance = Math.abs(estimate - left);
        const upDistance = Math.abs(estimate - up);
        const cornerDistance = Math.abs(estimate - upperLeft);
        prediction = leftDistance <= upDistance && leftDistance <= cornerDistance
          ? left
          : upDistance <= cornerDistance ? up : upperLeft;
      }
      rows[y * stride + x] = (byte + prediction) & 0xff;
    }
  }
  for (let index = 0; index < rows.length; index += channels) {
    const hasAlpha = channels === 2 || channels === 4;
    const alpha = hasAlpha ? rows[index + channels - 1] : 255;
    if (alpha === 0) {
      continue;
    }
    for (let channel = 0; channel < channels; channel += 1) {
      if (rows[index + channel] !== 0) {
        return true;
      }
    }
  }
  return false;
}
