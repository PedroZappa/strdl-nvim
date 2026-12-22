/**
 * Deterministic specs for exclusive temporary PNG frame writes.
 *
 * Validates the PNG signature gate, unpredictable exclusive filenames,
 * restricted file mode, replacement cleanup and refusal to reuse symlinks or
 * non-owned files. Only local temp directories are used; no browser, network
 * or Neovim process is involved.
 *
 * @module tests.helper.tmp-png
 */
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, stat, symlink, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { deflateSync } from 'node:zlib';
import { isPngSignature, writeTempPng } from '../../runtime-helper/tmp_png.mjs';

/**
 * Build one CRC-protected PNG chunk.
 *
 * @param {string} type - Four-character chunk type.
 * @param {Buffer} data - Chunk payload.
 * @returns {Buffer} Complete chunk bytes.
 */
function pngChunk(type, data) {
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const out = Buffer.alloc(12 + data.length);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc32(body), 4 + body.length);
  return out;
}

/**
 * Generate a minimal valid PNG buffer for tests.
 *
 * @returns {Buffer} Validated PNG bytes.
 */
function png() {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(1, 0);
  ihdr.writeUInt32BE(1, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', deflateSync(Buffer.from([0, 0, 0, 0]))),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

/**
 * Compute a CRC-32 checksum for a PNG chunk.
 *
 * @param {Buffer} body - Chunk type plus payload.
 * @returns {number} Unsigned CRC-32 value.
 */
function crc32(body) {
  let crc = 0xffffffff;
  for (const byte of body) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

export default [
  {
    name: 'temp PNG writes are exclusive, unpredictable and mode 0600',
    async fn() {
      const dir = await mkdtemp(path.join(os.tmpdir(), 'strdl-tmp-png-'));
      try {
        const bytes = png();
        assert.equal(isPngSignature(bytes), true);
        assert.equal(isPngSignature(Buffer.from('not a png')), false);
        assert.throws(() => writeTempPng(Buffer.from('not a png'), { dir }), /not a PNG/);

        const first = writeTempPng(bytes, { dir, prefix: 'strdl-inline-_pianoroll' });
        assert.match(path.basename(first), /^strdl-inline-_pianoroll-[0-9a-f-]{36}\.png$/);
        assert.equal((await stat(first)).mode & 0o777, 0o600);
        assert.deepEqual(await readFile(first), bytes);

        const second = writeTempPng(bytes, { dir, prefix: 'strdl-inline-_pianoroll', previous: first });
        assert.notEqual(second, first);
        await assert.rejects(readFile(first), { code: 'ENOENT' });
        assert.deepEqual(await readFile(second), bytes);

        const reused = writeTempPng(bytes, { dir, reuse: second });
        assert.equal(reused, second, 'an owned regular file may be reused');
      } finally {
        await rm(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'temp PNG reuse refuses symlinks and foreign files',
    async fn() {
      const dir = await mkdtemp(path.join(os.tmpdir(), 'strdl-tmp-link-'));
      try {
        const bytes = png();
        const target = path.join(dir, 'victim.png');
        await writeFile(target, 'do not touch');
        const link = path.join(dir, 'strdl-inline-evil.png');
        await symlink(target, link);
        const written = writeTempPng(bytes, { dir, reuse: link });
        assert.notEqual(written, link, 'a symlink is never reused');
        assert.equal(await readFile(target, 'utf8'), 'do not touch');
        assert.deepEqual(await readFile(written), bytes);
      } finally {
        await rm(dir, { recursive: true, force: true });
      }
    },
  },
];
