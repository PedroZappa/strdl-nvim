/**
 * Deterministic gating specs for visual frames and controller lifecycle.
 *
 * Validates frame normalization, stream scheduling, visibility, pattern
 * batches and dispatcher methods against the hidden-engine `strdl/1` visual
 * contract. Clocks, engines and PNG bytes are injected local fakes — never a
 * real browser capture — with no real Chromium, LSP server, audio device or
 * network involved.
 *
 * @module tests.helper.visual
 */
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { deflateSync } from 'node:zlib';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { ProtocolError, request } from '../../runtime-helper/protocol.mjs';
import {
  normalizeFrame,
  normalizePatternBatch,
  createVisualController,
} from '../../runtime-helper/visuals.mjs';

/**
 * PNG file signature prefix used by the locally built test frames.
 *
 * Keeps generated data_url payloads recognisable as PNG to the frame
 * normalizer without reading any image from disk or a browser.
 */
const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
/**
 * Precomputed IEEE CRC-32 lookup table for PNG chunk checksums.
 *
 * Built once at module load so each fake PNG chunk can be checksummed without
 * a browser canvas or external image library.
 */
const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let crc = n;
  for (let bit = 0; bit < 8; bit += 1) {
    crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : (crc >>> 1) >>> 0;
  }
  return crc;
});

/**
 * Compute the IEEE CRC-32 checksum of a byte buffer.
 *
 * Used only to make locally generated PNG chunks structurally valid for the
 * frame normalizer; it never validates or decodes real image content.
 *
 * @param {Buffer} value - Bytes to checksum.
 * @returns {number} Unsigned 32-bit CRC of `value`.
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
 * Produces the four fields the frame normalizer inspects (length, type, data,
 * CRC) so frames can be built entirely in memory.
 *
 * @param {string} type - Four-character ASCII chunk type such as `IHDR`.
 * @param {Buffer} data - Raw chunk payload bytes.
 * @returns {Buffer} Serialized chunk with length, type, data and CRC.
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
 * Build a tiny, structurally valid PNG as a Buffer.
 *
 * The optional `tag` makes otherwise identical frames byte-distinct for
 * sequence assertions, and `extra` appends trailing bytes for oversize cases.
 * No browser or image encoder is involved.
 *
 * @param {number} [tag=1] - Byte embedded in IDAT to vary frame content.
 * @param {number} [extra=0] - Count of trailing bytes appended past IEND.
 * @returns {Buffer} 1x1 PNG bytes with the requested trailing padding.
 */
function png(tag = 1, extra = 0) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(1, 0);
  ihdr.writeUInt32BE(1, 4);
  ihdr[8] = 8;
  ihdr[9] = 0;
  const base = Buffer.concat([
    PNG_SIGNATURE,
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(Buffer.from([0, tag]))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
  return extra > 0 ? Buffer.concat([base, Buffer.alloc(extra)]) : base;
}

/**
 * Build a visual frame payload with a generated PNG data URL.
 *
 * Supplies the fields `normalizeFrame()` expects and lets a case override any
 * of them via `raw` to exercise malformed or conflicting input.
 *
 * @param {object} [raw={}] - Fields that override the generated defaults.
 * @param {object} [options={}] - Build knobs: `tag` varies bytes, `extra` pads.
 * @returns {object} Frame-shaped payload with `data_url`, `width` and `height`.
 */
function frame(raw = {}, options = {}) {
  return {
    data_url: `data:image/png;base64,${png(options.tag ?? 1, options.extra ?? 0).toString('base64')}`,
    width: 1,
    height: 1,
    ...raw,
  };
}

/**
 * Build a deterministic clock and task scheduler for controller specs.
 *
 * Replaces timers with an explicit task map so capture throttling and
 * latest-frame coalescing can be advanced one step at a time without waiting
 * on real time or touching browser scheduling.
 *
 * @param {number} [initial=0] - Starting clock value in milliseconds.
 * @returns {object} Clock facade with scheduling, advancement and run helpers.
 */
function makeClock(initial = 0) {
  let time = initial;
  let next_id = 1;
  const tasks = new Map();
  /**
   * Register a callback to run at or after the injected delay.
   *
   * Negative and non-numeric delays are clamped to zero; the generated id is
   * monotonic so equal-time tasks keep insertion order.
   *
   * @param {function} fn - Callback to invoke when the task becomes due.
   * @param {number} [delay=0] - Delay in clock milliseconds.
   * @returns {number} Monotonic task identifier usable with `cancel`.
   */
  const scheduler = (fn, delay = 0) => {
    const id = next_id;
    next_id += 1;
    tasks.set(id, { fn, at: time + Math.max(0, Number(delay) || 0) });
    return id;
  };
  /**
   * Remove a scheduled task so it can never run.
   *
   * @param {number} id - Identifier returned by `scheduler`.
   * @returns {boolean} True when a task was present and was removed.
   */
  const cancel = (id) => tasks.delete(id);
  /**
   * Move the injected clock forward, making more tasks eligible to run.
   *
   * @param {number} ms - Milliseconds to add to the current clock value.
   * @returns {void} Nothing; only the captured `time` is mutated.
   */
  const advance = (ms) => {
    time += ms;
  };
  /**
   * List due tasks in scheduled-time then insertion-time order.
   *
   * @returns {Array<[number, {fn: function, at: number}]>} Due task entries,
   *   sorted so earlier and older tasks run first.
   */
  const due = () => [...tasks.entries()]
    .filter(([, task]) => task.at <= time)
    .sort((left, right) => left[1].at - right[1].at || left[0] - right[0]);

  /**
   * Run the earliest due task, if any, and remove it from the queue.
   *
   * @returns {boolean} True when a task ran, false when nothing was due.
   */
  function runNext() {
    const next = due()[0];
    if (!next) {
      return false;
    }
    tasks.delete(next[0]);
    next[1].fn();
    return true;
  }

  /**
   * Run only the latest due task, leaving all other due tasks queued.
   *
   * Models the "latest frame wins" policy by dropping everything the
   * controller scheduled before the final entry.
   *
   * @returns {boolean} True when a task ran, false when nothing was due.
   */
  function runLast() {
    const available = due();
    const last = available[available.length - 1];
    if (!last) {
      return false;
    }
    tasks.delete(last[0]);
    last[1].fn();
    return true;
  }

  /**
   * Drain every currently due task by repeatedly running the earliest one.
   *
   * @returns {number} Count of tasks that ran.
   */
  function runDue() {
    let count = 0;
    while (runNext()) {
      count += 1;
    }
    return count;
  }

  return { now: () => time, scheduler, cancel, advance, runNext, runLast, runDue, pending: () => tasks.size };
}

/**
 * Yield through timer and immediate microtasks so async fakes can complete.
 *
 * Gives controller callbacks a deterministic chance to resolve between a
 * scheduled run and an assertion, without depending on wall-clock time.
 *
 * @returns {Promise<void>} Resolves once the queued microtasks have drained.
 */
async function settle() {
  await new Promise((resolve) => setTimeout(resolve, 0));
  await new Promise((resolve) => setImmediate(resolve));
  await new Promise((resolve) => setImmediate(resolve));
}

/**
 * Build a call-counting engine stub with optional capture results.
 *
 * Mirrors only the transport methods the visual dispatcher calls, so specs can
 * assert attach/detach/close ordering without starting a real hidden engine.
 *
 * @param {object} [overrides={}] - Optional `capture()` result provider.
 * @returns {object} Engine stub with a `calls` counter map and transport methods.
 */
function makeEngineStub(overrides = {}) {
  const calls = { attach: 0, detach: 0, close: 0, capture: 0, patterns: 0 };
  return {
    calls,
    /**
     * Record an attachment and return an empty transport handle.
     *
     * @returns {object} Empty handle accepted by the dispatcher.
     */
    attach() {
      calls.attach += 1;
      return {};
    },
    /**
     * Record a transport detach without tearing down any real process.
     *
     * @returns {void} Nothing; only increments the `detach` counter.
     */
    detach() {
      calls.detach += 1;
    },
    /**
     * Record a close and return an empty result payload.
     *
     * @returns {Promise<object>} Empty object after the counter is updated.
     */
    async close() {
      calls.close += 1;
      return {};
    },
    /**
     * Record a capture attempt and return the configured fake result.
     *
     * @returns {Promise<*>} Override result when supplied, otherwise null.
     */
    async captureFrame() {
      calls.capture += 1;
      return typeof overrides.capture === 'function' ? overrides.capture() : null;
    },
    /**
     * Record a pattern poll and return no events.
     *
     * @returns {Promise<null>} Always null for this stub.
     */
    async patternEvents() {
      calls.patterns += 1;
      return null;
    },
  };
}

export default [
  {
    name: 'visual frame normalization accepts PNG data and rejects malformed or oversize payloads',
    fn() {
      const fixture = png(1);
      const normalized = normalizeFrame(frame(), {
        stream_id: 'draw-1',
        source: 'draw',
        seq: 3,
        ts_ms: 1234,
      });
      assert.deepEqual(normalized, {
        stream_id: 'draw-1',
        source: 'draw',
        view: 'pianoroll',
        window: 'strdl://visual/draw',
        seq: 3,
        ts_ms: 1234,
        encoding: 'base64-png',
        mime: 'image/png',
        width: 1,
        height: 1,
        bytes: fixture.length,
        data: fixture.toString('base64'),
      });

      const base = { stream_id: 'draw-1', source: 'draw', seq: 1, ts_ms: 1 };
      assert.throws(
        () => normalizeFrame({ ...frame(), data: 'bm90LWEtcG5n' }, base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeFrame(frame({ width: 0 }), base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeFrame(frame({ bytes: 999 }), base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeFrame(frame({ source: 'native' }), base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      for (const view of ['pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope']) {
        assert.equal(normalizeFrame(frame({ view }), base).view, view, `${view} is canonical`);
      }
      assert.throws(
        () => normalizeFrame(frame({ view: 'unknown-view' }), base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_view',
      );
      assert.throws(
        () => normalizeFrame({ ...frame(), bytes: png(1).length - 8, data: png(1).subarray(0, png(1).length - 8).toString('base64') }, base),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizeFrame(frame({}, { extra: 64 }), { ...base, max_frame_bytes: 8 }),
        (error) => error instanceof ProtocolError && error.code === 'frame_oversize',
      );
    },
  },
  {
    name: 'visual controller warns and skips invalid and oversize frames without payload data',
    async fn() {
      const clock = makeClock();
      const emitted = [];
      const warnings = [];
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        onWarning: (data) => warnings.push(data),
        captureFrame: async () => null,
      });
      controller.configure({ max_frame_bytes: 8 });
      const { stream_id } = controller.start({ source: 'draw' });

      controller.pushFrame(stream_id, { data_url: 'data:image/png;base64,bm90', width: 1, height: 1 });
      controller.pushFrame(stream_id, frame({}, { extra: 64 }));
      await settle();
      clock.runDue();

      assert.deepEqual(warnings.map((entry) => entry.code), ['frame_invalid', 'frame_oversize']);
      assert.ok(warnings.every((entry) => !('data' in entry)));
      assert.equal(emitted.filter((entry) => entry.event === 'visual_frame').length, 0);
      controller.close();
    },
  },
  {
    name: 'newest frame wins with bounded queue and monotonic sequence gaps',
    async fn() {
      const clock = makeClock();
      const emitted = [];
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        captureFrame: async () => null,
      });
      const { stream_id } = controller.start({ source: 'draw', fps: 10 });
      assert.deepEqual(controller.pushFrame(stream_id, frame({}, { tag: 1 })), { seq: 1 });
      assert.deepEqual(controller.pushFrame(stream_id, frame({}, { tag: 2 })), { seq: 2 });
      assert.deepEqual(controller.pushFrame(stream_id, frame({}, { tag: 3 })), { seq: 3 });

      clock.runLast();
      await settle();
      const frames = emitted.filter((entry) => entry.event === 'visual_frame');
      assert.equal(frames.length, 1, 'only the newest pending frame is emitted');
      assert.equal(frames[0].params.seq, 3, 'dropped frames leave visible gaps');
      assert.equal(frames[0].params.data, png(3).toString('base64'));
      controller.close();
    },
  },
  {
    name: 'start_visual joins equivalent streams and replaces changed views',
    fn() {
      const clock = makeClock();
      const controller = createVisualController({
        emit: () => {},
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        captureFrame: async () => null,
      });

      const first = controller.start({ source: 'draw', view: 'spiral', fps: 10 });
      const joined = controller.start({ source: 'draw', view: 'spiral', fps: 10 });
      assert.equal(joined.stream_id, first.stream_id, 'equivalent start joins the active stream');
      assert.equal(controller.status().streams.length, 1, 'joining does not create a duplicate stream');

      const replaced = controller.start({ source: 'draw', view: 'scope', fps: 10 });
      assert.notEqual(replaced.stream_id, first.stream_id, 'changed view gets a new stream_id');
      assert.equal(controller.status().streams.length, 1, 'replaced stream is destroyed');
      assert.equal(controller.status().streams[0].view, 'scope', 'replacement uses the requested view');
      assert.throws(
        () => controller.start({ source: 'draw', view: 'step-grid' }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_view',
      );
      controller.close();
    },
  },
  {
    name: 'frame capture throttles against injected clock and scheduler',
    async fn() {
      const clock = makeClock(1000);
      const emitted = [];
      let captures = 0;
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        captureFrame: async () => {
          captures += 1;
          return frame({}, { tag: captures });
        },
      });
      controller.start({ source: 'draw', fps: 10 });

      clock.runDue();
      await settle();
      clock.runDue();
      assert.equal(captures, 1);

      clock.advance(40);
      clock.runDue();
      assert.equal(captures, 1, 'no capture before the fps interval elapses');

      clock.advance(60);
      clock.runDue();
      await settle();
      clock.runDue();
      assert.equal(captures, 2);
      const frames = emitted.filter((entry) => entry.event === 'visual_frame');
      assert.deepEqual(frames.map((entry) => entry.params.seq), [1, 2]);
      controller.close();
    },
  },
  {
    name: 'visibility pauses and resumes capture with structured visibility events',
    async fn() {
      const clock = makeClock();
      const emitted = [];
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        captureFrame: async () => null,
      });
      const { stream_id } = controller.start({ source: 'draw' });
      const paused = controller.visibility({ source: 'draw', visible: false, window: 'strdl://visual/draw' });
      assert.equal(paused.visible, false);
      assert.equal(controller.status().streams[0].state, 'paused');

      controller.pushFrame(stream_id, frame({}, { tag: 9 }));
      clock.runDue();
      await settle();
      assert.equal(emitted.filter((entry) => entry.event === 'visual_frame').length, 0);

      const resumed = controller.visibility({ source: 'draw', visible: true, window: 'strdl://visual/draw' });
      assert.equal(resumed.visible, true);
      assert.equal(controller.status().streams[0].state, 'running');
      controller.pushFrame(stream_id, frame({}, { tag: 10 }));
      clock.runLast();
      await settle();
      assert.equal(emitted.filter((entry) => entry.event === 'visual_frame').length, 1);

      const visibility = emitted.filter((entry) => entry.event === 'visual_visibility');
      assert.deepEqual(visibility.map((entry) => entry.params.visible), [true, false, true]);
      controller.close();
    },
  },
  {
    name: 'pause_when_hidden=false keeps capture running while a window is hidden',
    async fn() {
      const clock = makeClock();
      const emitted = [];
      let captures = 0;
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        captureFrame: async () => {
          captures += 1;
          return frame({}, { tag: captures });
        },
      });
      controller.configure({ pause_when_hidden: false });
      controller.start({ source: 'draw', fps: 10 });
      controller.visibility({ source: 'draw', visible: false, window: 'strdl://visual/draw' });
      assert.equal(controller.status().streams[0].state, 'running');

      clock.runNext();
      await settle();
      clock.runDue();
      assert.equal(captures, 1);
      assert.equal(emitted.filter((entry) => entry.event === 'visual_frame').length, 1);
      controller.close();
    },
  },
  {
    name: 'visual methods dispatch over strdl/1 with stable status shape and applied config',
    async fn() {
      const emitted = [];
      const engine = makeEngineStub({ capture: () => frame() });
      const dispatcher = createDispatcher({
        emit: (envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });

      const hello = await dispatcher.dispatch(request(1, 'hello', {}));
      assert.deepEqual(hello.result.capabilities.visual.sources, ['draw', 'hydra', 'native']);
      assert.equal(hello.result.capabilities.visual.applied.fps, 12);

      const connected = await dispatcher.dispatch(request(2, 'connect', {}));
      assert.equal(connected.ok, true);

      const configured = await dispatcher.dispatch(request(3, 'configure_visual', {
        fps: 8,
        max_frame_bytes: 1024,
        layout: 'focus',
        pause_when_hidden: false,
        sources: { draw: { enabled: true } },
        accessible: { no_color: true },
      }));
      assert.equal(configured.ok, true);
      assert.equal(configured.result.applied.fps, 8);
      assert.equal(configured.result.applied.layout, 'focus');
      assert.deepEqual(configured.result.applied.accessible, { no_color: true });

      const started = await dispatcher.dispatch(request(4, 'start_visual', { source: 'draw', view: 'spiral' }));
      assert.equal(started.ok, true);
      assert.equal(started.result.stream_id, 'draw-1');
      assert.equal(started.result.window, 'strdl://visual/draw');

      const status = await dispatcher.dispatch(request(5, 'visual_status', {}));
      assert.deepEqual(Object.keys(status.result.streams[0]), [
        'stream_id', 'source', 'view', 'window', 'state', 'fps', 'visible',
      ]);
      assert.equal(status.result.streams[0].fps, 8);
      assert.equal(status.result.streams[0].state, 'running');

      const providerStatus = await dispatcher.dispatch(request(6, 'status', {}));
      assert.equal(providerStatus.result.visual.applied.fps, 8);
      assert.equal(providerStatus.result.visual.streams.length, 1);

      const snapshotDir = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp9-'));
      try {
        await settle();
        const snapshotPath = path.join(snapshotDir, 'draw.png');
        const saved = await dispatcher.dispatch(request(7, 'visual.snapshot', {
          path: snapshotPath,
          source: 'draw',
          window: 'strdl://visual/draw',
        }));
        assert.equal(saved.ok, true, saved.error?.message);
        assert.deepEqual(Object.keys(saved.result), ['path', 'bytes']);
        assert.equal(saved.result.path, snapshotPath);
        assert.equal(saved.result.bytes, png(1).length);
        assert.deepEqual(await readFile(snapshotPath), png(1));

        const denied = await dispatcher.dispatch(request(8, 'visual.snapshot', {
          path: path.join(snapshotDir, 'native.png'),
          source: 'native',
        }));
        assert.ok(['invalid_params', 'snapshot_unavailable'].includes(denied.error.code));
      } finally {
        await rm(snapshotDir, { recursive: true, force: true });
      }

      const visibility = await dispatcher.dispatch(request(9, 'visual_visibility', {
        source: 'draw',
        visible: false,
        window: 'strdl://visual/draw',
      }));
      assert.equal(visibility.result.visible, false);

      const stopped = await dispatcher.dispatch(request(10, 'stop_visual', { stream_id: 'draw-1' }));
      assert.equal(stopped.result.stopped, true);
      assert.equal(stopped.result.stream_id, 'draw-1');
      assert.ok(emitted.every((entry) => entry.version === 'strdl/1'));
      assert.ok(emitted.some((entry) => entry.event === 'visual_visibility' && entry.params.visible === false));
      assert.ok(emitted.some((entry) => entry.event === 'visual_status' && entry.params.streams.length === 0));
      await dispatcher.close();
    },
  },
  {
    name: 'disconnect pauses streams, connect resumes them, and quit destroys streams',
    async fn() {
      const emitted = [];
      const engine = makeEngineStub();
      const dispatcher = createDispatcher({
        emit: (envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      await dispatcher.dispatch(request(3, 'start_visual', { source: 'draw' }));
      await dispatcher.dispatch(request(4, 'start_visual', { source: 'native' }));
      await dispatcher.dispatch(request(5, 'visual.visibility', { source: 'native', visible: false }));
      assert.equal((await dispatcher.dispatch(request(6, 'visual_status', {}))).result.streams.length, 2);

      await dispatcher.dispatch(request(7, 'disconnect', {}));
      const paused = (await dispatcher.dispatch(request(8, 'status', {}))).result.visual.streams;
      assert.equal(paused.length, 2);
      assert.ok(paused.every((stream) => stream.state === 'paused'));
      assert.equal(engine.calls.detach, 1);

      await dispatcher.dispatch(request(9, 'connect', {}));
      const resumed = (await dispatcher.dispatch(request(10, 'visual_status', {}))).result.streams;
      assert.equal(resumed.find((stream) => stream.source === 'draw').state, 'running');
      assert.equal(resumed.find((stream) => stream.source === 'native').state, 'paused',
        'a stream hidden before disconnect stays paused');

      await dispatcher.dispatch(request(11, 'quit', {}));
      assert.equal(engine.calls.close, 1);
      const statusEvents = emitted.filter((entry) => entry.event === 'visual_status');
      assert.equal(statusEvents[statusEvents.length - 1].params.streams.length, 0);
      await dispatcher.close();
    },
  },
  {
    name: 'pattern batches normalize event fields and stream through the controller',
    async fn() {
      const raw = {
        cycle: 3,
        events: [
          { onset: 0, duration: 0.25, value: 'bd', note: 36, velocity: 0.9, label: 'bd' },
          { onset: 0.5, duration: 0.25, value: 'hh' },
        ],
      };
      assert.deepEqual(normalizePatternBatch(raw, { stream_id: 'native-1', seq: 2 }), {
        stream_id: 'native-1',
        source: 'native',
        view: 'steps',
        window: 'strdl://visual/native',
        seq: 2,
        cycle: 3,
        events: [
          { onset: 0, duration: 0.25, value: 'bd', note: 36, velocity: 0.9, label: 'bd' },
          { onset: 0.5, duration: 0.25, value: 'hh', note: null, velocity: null, label: null },
        ],
      });
      assert.throws(
        () => normalizePatternBatch({ ...raw, source: 'draw' }, { stream_id: 'native-1', seq: 1 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );

      const clock = makeClock();
      const emitted = [];
      let cycle = 0;
      const controller = createVisualController({
        emit: (envelope) => emitted.push(envelope),
        now: clock.now,
        scheduler: clock.scheduler,
        cancel: clock.cancel,
        patternSource: async () => {
          cycle += 1;
          return { cycle, events: [{ onset: 0, duration: 1, value: 'bd' }] };
        },
      });
      controller.start({ source: 'native' });
      clock.runNext();
      await settle();
      clock.runDue();

      const batches = emitted.filter((entry) => entry.event === 'pattern_events');
      assert.equal(batches.length, 1);
      assert.equal(batches[0].params.cycle, 1);
      assert.deepEqual(batches[0].params.events[0], {
        onset: 0,
        duration: 1,
        value: 'bd',
        note: null,
        velocity: null,
        label: null,
      });
      controller.close();
    },
  },
  {
    name: 'pattern batches preserve the playing flag for source highlighting',
    fn() {
      const base = { cycle: 3, events: [{ onset: 0, duration: 0.25, value: 'bd' }] };
      const stopped = normalizePatternBatch({ ...base, playing: false },
        { stream_id: 'native-1', seq: 1 });
      const playing = normalizePatternBatch({ ...base, playing: true },
        { stream_id: 'native-1', seq: 2 });
      assert.equal(stopped.playing, false, 'a stopped set is forwarded');
      assert.equal(playing.playing, true, 'a playing set is forwarded');
      assert.equal(normalizePatternBatch(base, { stream_id: 'native-1', seq: 3 }).playing,
        undefined, 'older batches without the flag are unchanged');
    },
  },
  {
    name: 'pattern batches preserve additive time and absolute bounds',
    async fn() {
      const normalized = normalizePatternBatch({
        cycle: 4,
        time: 4.5,
        phase: 0.5,
        events: [
          {
            onset: 0.25, begin: 4.25, end: 4.75, duration: 0.5, value: 'bd',
            color: 'red', gain: 0.8, freq: 261.6, s: 'bd', activeLabel: 'BD',
            active: true, source_range: { start: 1, end: 9 }, tags: ['native-1-widget_0'],
          },
        ],
      }, { stream_id: 'native-1', seq: 1 });
      assert.equal(normalized.time, 4.5);
      assert.equal(normalized.phase, 0.5);
      assert.equal(normalized.events[0].begin, 4.25);
      assert.equal(normalized.events[0].end, 4.75);
      assert.equal(normalized.events[0].onset, 0.25);
      const withPastHaps = normalizePatternBatch({
        cycle: 4, time: 4.5, phase: 0.5,
        events: [{ onset: -1.5, begin: 2.5, duration: 0.25, value: 'bd' }],
      }, { stream_id: 'native-1', seq: 4 });
      assert.equal(withPastHaps.events[0].onset, -1.5);
      assert.equal(withPastHaps.events[0].begin, 2.5);
      assert.doesNotThrow(() => normalizePatternBatch({
        cycle: 4, time: 4.5, phase: 0.5,
        events: [{ onset: -2, begin: -2, end: -1.5, duration: 0.5, value: 'bd' }],
      }, { stream_id: 'native-1', seq: 6 }));
      assert.throws(
        () => normalizePatternBatch({
          cycle: 4, time: 4.5, phase: 2,
          events: [{ onset: 0, duration: 1, value: 'bd' }],
        }, { stream_id: 'native-1', seq: 5 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.equal(normalized.events[0].color, 'red');
      assert.equal(normalized.events[0].active, true);
      assert.equal(normalized.events[0].source_range.end, 9);
      assert.deepEqual(normalized.events[0].tags, ['native-1-widget_0']);
      assert.throws(
        () => normalizePatternBatch({
          cycle: 1, events: [{ onset: 0, duration: 1, color: 'x'.repeat(65) }],
        }, { stream_id: 'native-1', seq: 1 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.throws(
        () => normalizePatternBatch({ cycle: 1, time: -1, events: [] }, { stream_id: 'native-1', seq: 1 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
      assert.equal(normalizePatternBatch({
        cycle: 1, events: [{ onset: -2, duration: 1, begin: -2, end: -1 }],
      }, { stream_id: 'native-1', seq: 7 }).events[0].begin, -2);
      assert.throws(
        () => normalizePatternBatch({
          cycle: 1, events: [{ onset: 0, duration: 1, begin: -5 }],
        }, { stream_id: 'native-1', seq: 1 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
    },
  },
  {
    name: 'analyzer samples are bounded and additive to pattern batches',
    async fn() {
      const batch = normalizePatternBatch({
        cycle: 1,
        events: [{ onset: 0, duration: 1, value: 'bd' }],
        analyzer: { time: [0, 0.5, -0.5], frequency: [-90, -40, 0] },
      }, { stream_id: 'native-1', seq: 1 });
      assert.deepEqual(batch.analyzer, { time: [0, 0.5, -0.5], frequency: [-90, -40, 0] });
      const noAnalyzer = normalizePatternBatch({
        cycle: 1, events: [{ onset: 0, duration: 1, value: 'bd' }],
      }, { stream_id: 'native-1', seq: 2 });
      assert.equal(noAnalyzer.analyzer, undefined);
      assert.throws(
        () => normalizePatternBatch({
          cycle: 1, events: [{ onset: 0, duration: 1, value: 'bd' }],
          analyzer: { time: new Array(65).fill(0) },
        }, { stream_id: 'native-1', seq: 3 }),
        (error) => error instanceof ProtocolError && error.code === 'invalid_params',
      );
    },
  },
  {
    name: 'engine visual wrappers normalize mirror results and refuse detached transport',
    async fn() {
      const previousWindow = globalThis.window;
      globalThis.window = {
        strudelMirror: {
          /**
           * Return a fake captured frame sized from the requested maximum.
           *
           * @param {object} payload - Capture request with `max_width` and
           *   `max_height` bounds supplied by the engine wrapper.
           * @returns {Promise<object>} Frame with `data_url`, `width` and `height`.
           */
          async captureFrame(payload) {
            return {
              data_url: 'data:image/png;base64,aVBCT1I=',
              width: payload.max_width ?? 4,
              height: payload.max_height ?? 3,
            };
          },
          /**
           * Return one fixed pattern batch without touching a live runtime.
           *
           * @returns {Promise<object>} Batch with `cycle` and a single event.
           */
          async patternEvents() {
            return { cycle: 2, events: [{ onset: 0, duration: 1, value: 'bd' }] };
          },
        },
      };

      try {
        const payloads = [];
        const page = {
          /**
           * Invoke the browser-side function locally and record its payload.
           *
           * Stands in for a Chromium page so wrapper argument forwarding can be
           * asserted without a real browser or remote evaluation.
           *
           * @param {function} fn - Browser-side function to call with `payload`.
           * @param {object} payload - Arguments object forwarded by the engine.
           * @returns {Promise<*>} Whatever `fn` returns for the fake payload.
           */
          async evaluate(fn, payload) {
            payloads.push(payload);
            return fn(payload);
          },
        };
        const engine = createEngine(page, { session: 'unit' });

        const captured = await engine.captureFrame('draw', 'pianoroll', { max_width: 8 });
        assert.deepEqual(Object.keys(captured), ['data_url', 'width', 'height']);
        assert.equal(captured.width, 8);
        assert.equal(payloads[0].source, 'draw');
        assert.equal(payloads[0].view, 'pianoroll');

        const patterns = await engine.patternEvents('native', 'steps');
        assert.equal(patterns.cycle, 2);
        assert.deepEqual(patterns.events[0], {
          onset: 0,
          duration: 1,
          value: 'bd',
          note: null,
          velocity: null,
          label: null,
        });
        assert.equal(payloads[1].source, 'native');

        engine.detach();
        const refusedFrame = await engine.captureFrame('draw', 'pianoroll').catch((error) => error);
        const refusedPatterns = await engine.patternEvents('native', 'steps').catch((error) => error);
        assert.ok(refusedFrame instanceof ProtocolError);
        assert.equal(refusedFrame.code, 'engine_not_connected');
        assert.equal(refusedPatterns.code, 'engine_not_connected');
        assert.equal(payloads.length, 2, 'a detached engine does not touch the page');
        await engine.close();
      } finally {
        if (previousWindow === undefined) {
          delete globalThis.window;
        } else {
          globalThis.window = previousWindow;
        }
      }
    },
  },
];
