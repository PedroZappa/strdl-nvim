/**
 * Bridge normalised Hydra `visual_frame` events to bounded `visual_image`.
 *
 * The hidden page already captures the tagged Hydra WebGL canvas and the visual
 * controller emits a normalised `visual_frame` carrying a base64 PNG. This
 * module performs the last hop: it bounds and writes those PNG bytes to an
 * exclusive, unpredictable local file, then emits a `visual_image` event with
 * the stable path-based shape the Neovim renderer consumes. Replaced frames are
 * unlinked. Only the `hydra` source is accepted; no pixel data crosses the
 * protocol, no package is added and no browser is opened here.
 *
 * @module strdl-helper/visual_image
 */

import { INLINE_IMAGE_LIMITS } from './events.mjs';
import { ProtocolError, event } from './protocol.mjs';
import { writeTempPng } from './tmp_png.mjs';
import { VISUAL_WINDOWS } from './visuals.mjs';

/**
 * Bounds and local seams accepted by the Hydra bridge.
 *
 * @typedef {object} VisualImageOptions
 * @property {number} [max_bytes] - Maximum decoded PNG size.
 * @property {number} [max_dimension] - Maximum PNG width or height.
 * @property {string} [session] - Session identifier attached to the event.
 * @property {string} [dir] - Local directory for the PNG fixture path.
 */

/**
 * Source tag carried by the bridged inline image.
 */
const SOURCE = 'hydra';

/**
 * Widget type the Neovim renderer anchors Hydra frames to.
 */
const WIDGET_TYPE = 'hydra';

/**
 * Latest emitted path and sequence per `(dir, session)` stream.
 *
 * Enables safe reuse for an identical sequence while bounding temp files to
 * one live frame per stream.
 */
const streamFrames = new Map();

/**
 * Stable key shared by frames of the single Hydra canvas.
 */
const WIDGET_KEY = 'hydra:0';

/**
 * PNG file signature used to reject non-PNG frame data.
 */
const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Construct a non-retryable invalid-parameters protocol error.
 *
 * @param {string} message - Human-readable explanation.
 * @returns {ProtocolError} Error ready to be thrown by the caller.
 * @private
 */
function invalid(message) {
  return new ProtocolError('invalid_params', message, false);
}

/**
 * Test whether a value is a non-negative integer.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True only for non-negative integer numbers.
 * @private
 */
function isNonNegativeInt(value) {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0;
}

/**
 * Validate a Hydra frame and prepare its bounded inline-image payload.
 *
 * Requires the `hydra` source, a non-negative integer sequence, positive bounds
 * within the shared inline-image limits, a non-empty base64 PNG and a valid PNG
 * signature. Oversize data raises a retryable `frame_oversize` error; every
 * other violation raises `invalid_params`. Nothing is written or emitted here.
 *
 * @param {Record<string, unknown>} frame - Normalised `visual_frame` params.
 * @param {VisualImageOptions} [options={}] - Bounds and local seams.
 * @returns {{params: Record<string, unknown>, bytes: Buffer}} Validated metadata
 *   and decoded PNG bytes.
 * @throws {ProtocolError} For an unsupported source, bad sequence, bad bounds,
 *   malformed base64, oversize data or a non-PNG payload.
 */
export function visualImageFrame(frame, options = {}) {
  if (!frame || typeof frame !== 'object' || Array.isArray(frame)) {
    throw invalid('Hydra visual_image requires a frame object.');
  }
  if (frame.source !== SOURCE) {
    throw invalid('Hydra visual_image requires source hydra.');
  }
  if (!isNonNegativeInt(frame.seq)) {
    throw invalid('Hydra visual_image requires an integer seq.');
  }
  const max_bytes = options.max_bytes ?? INLINE_IMAGE_LIMITS.max_bytes;
  const max_dimension = options.max_dimension ?? INLINE_IMAGE_LIMITS.max_dimension;
  if (typeof max_bytes !== 'number' || !Number.isInteger(max_bytes) || max_bytes <= 0
    || typeof max_dimension !== 'number' || !Number.isInteger(max_dimension)
    || max_dimension <= 0) {
    throw invalid('Hydra visual_image bounds must be positive integers.');
  }
  for (const field of ['width', 'height']) {
    const value = frame[field];
    if (typeof value !== 'number' || !Number.isInteger(value)
      || value <= 0 || value > max_dimension) {
      throw invalid(`Hydra visual_image requires a bounded integer ${field}.`);
    }
  }
  if (typeof frame.data !== 'string' || frame.data.length === 0
    || frame.data.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(frame.data)) {
    throw invalid('Hydra visual_image requires base64 PNG data.');
  }
  const bytes = Buffer.from(frame.data, 'base64');
  if (bytes.length === 0) {
    throw invalid('Hydra visual_image requires non-empty PNG data.');
  }
  if (bytes.length > max_bytes) {
    throw new ProtocolError('frame_oversize', 'Hydra frame exceeded max_bytes.', true);
  }
  if (bytes.length < PNG_SIGNATURE.length
    || !bytes.subarray(0, PNG_SIGNATURE.length).equals(PNG_SIGNATURE)) {
    throw invalid('Hydra frame data is not a PNG.');
  }
  const session = typeof options.session === 'string' && options.session.length > 0
    ? options.session
    : 'default';
  /** @type {Record<string, unknown>} */
  const params = {
    widget_type: WIDGET_TYPE,
    widget_key: WIDGET_KEY,
    source: SOURCE,
    seq: frame.seq,
    width: frame.width,
    height: frame.height,
    view: typeof frame.view === 'string' && frame.view.length > 0
      ? frame.view
      : 'hydra',
    window: typeof frame.window === 'string' && frame.window.length > 0
      ? frame.window
      : VISUAL_WINDOWS.hydra,
    session,
  };
  return { params, bytes };
}

/**
 * Write one bounded Hydra frame locally and emit its `visual_image` event.
 *
 * The PNG path is immutable for a repeated call with the same sequence number
 * and stays inside `os.tmpdir()` unless a test supplies `dir`; earlier frames
 * for the same stream are unlinked. Local write failures propagate so a missing
 * image is reported rather than silently producing a path to nothing. The
 * returned params include the local `path` written for the frame.
 *
 * @param {Callable} emit - Sink receiving the constructed envelope.
 * @param {Record<string, unknown>} frame - Normalised `visual_frame` params.
 * @param {VisualImageOptions} [options={}] - Bounds, session and local path dir.
 * @returns {Record<string, unknown>} Emitted params, including the local path.
 * @throws {ProtocolError|Error} On invalid frames or a failed local write.
 */
export function emitVisualImage(emit, frame, options = {}) {
  const { params, bytes } = visualImageFrame(frame, options);
  const dir = typeof options.dir === 'string' && options.dir.length > 0
    ? options.dir : undefined;
  const session = String(params.session).replace(/[^a-zA-Z0-9_]/g, '_');
  const key = `${dir || 'tmp'}|${session}`;
  const previous = streamFrames.get(key);
  const sameSequence = previous && previous.seq === params.seq;
  const file = writeTempPng(bytes, {
    dir,
    prefix: `strdl-hydra-${session}`,
    reuse: sameSequence ? previous.path : null,
    previous: sameSequence ? null : (previous ? previous.path : null),
  });
  streamFrames.set(key, { seq: params.seq, path: file });
  const delivered = { ...params, path: file };
  emit(event('visual_image', delivered));
  return delivered;
}
