/**
 * Deterministic gating specs for the Hydra `visual_image` bridge.
 *
 * Exercises validation, bounded local PNG writes and the source-tagged
 * dispatcher bridge with in-memory PNG bytes and a fake hidden engine. No browser, WebGL,
 * network, visible window or installed dependency is involved; the real capture
 * path is proved separately by the opt-in `make real-engine-hydra` check.
 *
 * @module tests.helper.visual-image
 */
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { deflateSync } from 'node:zlib';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { ProtocolError, request } from '../../runtime-helper/protocol.mjs';
import { emitVisualImage, visualImageFrame } from '../../runtime-helper/visual_image.mjs';

/**
 * PNG file signature used to assemble in-memory fixtures.
 */
const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Precomputed CRC-32 lookup table for PNG chunk validation.
 */
const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let crc = n;
  for (let bit = 0; bit < 8; bit += 1) {
    crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : (crc >>> 1) >>> 0;
  }
  return crc;
});

/**
 * Compute the CRC-32 of a byte buffer using CRC_TABLE.
 *
 * @param {Buffer} value - Bytes to checksum.
 * @returns {number} Unsigned 32-bit CRC value.
 * @private
 */
function crc32(value) {
  let crc = 0xffffffff;
  for (const byte of value) {
    crc = (CRC_TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

/**
 * Assemble one length-prefixed, checksummed PNG chunk.
 *
 * @param {string} type - Four-character ASCII chunk type.
 * @param {Buffer} data - Raw chunk payload bytes.
 * @returns {Buffer} Serialized chunk with length, type, data and CRC.
 * @private
 */
function chunk(type, data) {
  const typeBuffer = Buffer.from(type, 'ascii');
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const checksum = Buffer.alloc(4);
  checksum.writeUInt32BE(crc32(Buffer.concat([typeBuffer, data])));
  return Buffer.concat([length, typeBuffer, data, checksum]);
}

/**
 * Build a tiny structurally valid 1x1 PNG as a Buffer.
 *
 * @param {number} [tag=1] - Byte embedded in IDAT to vary frame bytes.
 * @param {number} [extra=0] - Count of trailing padding bytes.
 * @returns {Buffer} PNG bytes with the requested padding.
 * @private
 */
function png(tag = 1, extra = 0) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(1, 0);
  ihdr.writeUInt32BE(1, 4);
  ihdr[8] = 8;
  const base = Buffer.concat([
    PNG_SIGNATURE,
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(Buffer.from([0, tag]))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
  return extra > 0 ? Buffer.concat([base, Buffer.alloc(extra)]) : base;
}

/**
 * Build a normalised Hydra frame from generated PNG bytes.
 *
 * @param {{tag?: number, extra?: number, seq?: number}} [options={}] - Frame knobs.
 * @returns {Record<string, unknown>} Normalised `visual_frame` params.
 * @private
 */
function hydraFrame(options = {}) {
  return {
    source: 'hydra',
    seq: options.seq ?? 1,
    width: 1,
    height: 1,
    view: 'hydra',
    window: 'strdl://visual/hydra',
    data: png(options.tag ?? 1, options.extra ?? 0).toString('base64'),
  };
}

/**
 * Yield through timers and microtasks so fake controller callbacks complete.
 *
 * @returns {Promise<void>} Resolves once queued callbacks have drained.
 * @private
 */
async function settle() {
  await new Promise((resolve) => setTimeout(resolve, 50));
  await new Promise((resolve) => setImmediate(resolve));
  await new Promise((resolve) => setImmediate(resolve));
}

/**
 * Build a minimal hidden-engine stub that produces Hydra PNG frames.
 *
 * Only the transport and visual capture seams the dispatcher calls are
 * present; no browser process or page is created.
 *
 * @param {{tag?: number}} [options={}] - Byte tag used by captured frames.
 * @returns {object} Engine stub with attach/detach/close and visual hooks.
 * @private
 */
function hydraEngine(options = {}) {
  return {
    /** @returns {object} Empty transport handle. */
    attach() {
      return {};
    },
    /** @returns {void} No value; detach is a local no-op. */
    detach() {},
    /** @returns {Promise<object>} Empty result. */
    async close() {
      return {};
    },
    /** @returns {Promise<object>} A captured Hydra data URL. */
    async captureFrame() {
      return {
        data_url: `data:image/png;base64,${png(options.tag ?? 1).toString('base64')}`,
        width: 1,
        height: 1,
      };
    },
    /** @returns {Promise<null>} No native pattern batch. */
    async patternEvents() {
      return null;
    },
  };
}

export default [
  {
    name: 'Hydra frame metadata is bounded and source tagged',
    fn() {
      const frame = hydraFrame({ seq: 7 });
      const { params, bytes } = visualImageFrame(frame);
      assert.equal(params.source, 'hydra');
      assert.equal(params.widget_type, 'hydra');
      assert.equal(params.widget_key, 'hydra:0');
      assert.equal(params.seq, 7);
      assert.equal(params.view, 'hydra');
      assert.equal(params.window, 'strdl://visual/hydra');
      assert.equal(params.session, 'default');
      assert.deepEqual(bytes, png(1));
      assert.equal('path' in params, false, 'metadata alone carries no local path');
      assert.throws(
        () => visualImageFrame({ ...frame, source: 'canvas' }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => visualImageFrame({ ...frame, seq: -1 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => visualImageFrame({ ...frame, width: 2048 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => visualImageFrame(hydraFrame({ extra: 32 }), { max_bytes: 8 }),
        (error) => error instanceof ProtocolError && error.code === 'frame_oversize',
      );
      assert.throws(
        () => visualImageFrame({ ...frame, data: Buffer.from('not a png').toString('base64') }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
    },
  },
  {
    name: 'the bridge writes one bounded local PNG and emits a versioned event',
    async fn() {
      const dir = await mkdtemp(path.join(os.tmpdir(), 'strdl-visual-image-'));
      try {
        /** @type {Array<Record<string, unknown>>} */
        const envelopes = [];
        const frame = hydraFrame({ seq: 3, tag: 2 });
        const first = emitVisualImage(
          (/** @type {Record<string, unknown>} */ envelope) => envelopes.push(envelope),
          frame,
          { dir, session: 'poc' },
        );
        assert.equal(envelopes.length, 1);
        assert.equal(envelopes[0].version, 'strdl/1');
        assert.equal(envelopes[0].event, 'visual_image');
        assert.equal(first.source, 'hydra');
        assert.equal(first.session, 'poc');
        assert.equal(typeof first.path, 'string');
        const firstPath = /** @type {string} */ (first.path);
        assert.ok(firstPath.startsWith(dir));
        assert.deepEqual(await readFile(firstPath), png(2));
        const again = emitVisualImage(() => {}, frame, { dir, session: 'poc' });
        assert.equal(again.path, firstPath, 'a frame path is immutable per sequence');
        const params = /** @type {Record<string, unknown>} */ (envelopes[0].params || {});
        assert.equal('data' in params, false, 'no base64 payload crosses the protocol');
      } finally {
        await rm(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'a hydra stream emits bounded visual_image frames locally',
    async fn() {
      const dir = await mkdtemp(path.join(os.tmpdir(), 'strdl-visual-seam-'));
      /** @type {Array<Record<string, unknown>>} */
      const emitted = [];
      let dispatcher = null;
      try {
        dispatcher = createDispatcher({
          emit: (/** @type {Record<string, unknown>} */ envelope) => emitted.push(envelope),
          engineFactory: async () => hydraEngine({ tag: 4 }),
          visual_image_dir: dir,
        });
        await dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', {}));
        const started = await dispatcher.dispatch(request(3, 'start_visual', {
          source: 'hydra', view: 'hydra', fps: 4,
        }));
        assert.equal(/** @type {Record<string, unknown>} */ (started).ok, true);
        await settle();
        const frames = emitted.filter((entry) => entry.event === 'visual_frame');
        const images = emitted.filter((entry) => entry.event === 'visual_image');
        assert.ok(frames.length > 0, 'the controller produced a real normalised frame');
        assert.ok(images.length > 0, 'the hydra frame was bridged locally');
        const image = /** @type {Record<string, unknown>} */ (images[0].params);
        const frame = /** @type {Record<string, unknown>} */ (frames[0].params);
        assert.equal(image.source, 'hydra');
        assert.equal(image.widget_type, 'hydra');
        assert.equal(image.seq, frame.seq);
        assert.equal(typeof image.path, 'string');
        assert.deepEqual(await readFile(/** @type {string} */ (image.path)), png(4));
        assert.ok(emitted.every((entry) => entry.version === 'strdl/1'));
      } finally {
        if (dispatcher) {
          await dispatcher.close();
        }
        await rm(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'a draw stream emits no hydra visual_image',
    async fn() {
      /** @type {Array<Record<string, unknown>>} */
      const emitted = [];
      let dispatcher = null;
      try {
        dispatcher = createDispatcher({
          emit: (/** @type {Record<string, unknown>} */ envelope) => emitted.push(envelope),
          engineFactory: async () => hydraEngine(),
        });
        await dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', {}));
        await dispatcher.dispatch(request(3, 'start_visual', { source: 'draw' }));
        await settle();
        const frame = emitted.find((entry) => entry.event === 'visual_frame');
        assert.ok(frame, 'the draw stream produced a frame');
        assert.equal(/** @type {Record<string, unknown>} */ (frame.params).source, 'draw');
        assert.equal(emitted.some((entry) => entry.event === 'visual_image'), false);
      } finally {
        if (dispatcher) {
          await dispatcher.close();
        }
      }
    },
  },
];
