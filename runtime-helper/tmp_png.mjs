/**
 * Exclusive, unpredictable temporary PNG writes for inline visual frames.
 *
 * Frame paths are delivered over the local `strdl/1` protocol to Neovim, so
 * they must resist symlink clobbering on shared `/tmp` hosts and must not leak
 * without bound over a long session. Every new file is created with `O_EXCL`
 * and mode `0600` under a UUID name; replaced frames are unlinked.
 *
 * @module strdl-helper/tmp_png
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Return whether bytes begin with the PNG file signature.
 *
 * @param {Buffer} bytes - Candidate frame payload.
 * @returns {boolean} True when the PNG signature matches.
 */
export function isPngSignature(bytes) {
  return Buffer.isBuffer(bytes) && bytes.length >= PNG_SIGNATURE.length
    && bytes.subarray(0, PNG_SIGNATURE.length).equals(PNG_SIGNATURE);
}

/**
 * Write PNG bytes to an exclusive, unpredictable temp file.
 *
 * Validates the PNG signature, rejects symlinks via `O_EXCL`, and cleans up
 * `previous` after a successful write. `reuse` allows an already-owned regular
 * file (mode 0600) to be returned unchanged for an identical frame sequence.
 *
 * @param {Buffer} bytes - Validated PNG payload.
 * @param {{dir?: string, prefix?: string, previous?: string|null, reuse?: string|null}} [options={}] -
 *   Directory, filename prefix and optional previous/reused frame path.
 * @returns {string} Absolute path of the written or reused file.
 * @throws {Error} If the payload is not a PNG or the exclusive write fails.
 */
export function writeTempPng(bytes, options = {}) {
  if (!isPngSignature(bytes)) {
    throw new Error('Inline frame is not a PNG.');
  }
  const dir = typeof options.dir === 'string' && options.dir.length > 0
    ? options.dir : os.tmpdir();
  const prefix = typeof options.prefix === 'string' && options.prefix.length > 0
    ? options.prefix.replace(/[^a-zA-Z0-9_-]/g, '_') : 'strdl-frame';
  if (typeof options.reuse === 'string' && options.reuse.length > 0) {
    try {
      const stats = fs.lstatSync(options.reuse);
      if (stats.isFile() && (stats.mode & 0o777) === 0o600) {
        return options.reuse;
      }
    } catch {
      // Fall through to a fresh exclusive file.
    }
  }
  const file = path.join(dir, `${prefix}-${crypto.randomUUID()}.png`);
  const fd = fs.openSync(file, 'wx', 0o600);
  try {
    fs.writeFileSync(fd, bytes);
  } finally {
    fs.closeSync(fd);
  }
  if (typeof options.previous === 'string' && options.previous !== file) {
    try {
      fs.unlinkSync(options.previous);
    } catch {
      // Best-effort cleanup of an earlier frame.
    }
  }
  return file;
}
