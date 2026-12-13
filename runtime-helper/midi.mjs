/**
 * WebMIDI enable/disable controller for the runtime helper.
 *
 * createMidiController() keeps the last applied enable state and lazily
 * resolves a peer: an injected `midiPeer` wins, otherwise the engine's
 * configureMidi() method is adapted into a peer. Enabling without an available
 * peer is rejected with `io_unavailable`; disabling and close() are best-effort.
 * No MIDI hardware is touched until enable is requested.
 *
 * @module strdl-helper/midi
 */

import { ProtocolError } from './protocol.mjs';

/**
 * Minimal MIDI peer contract required by this controller.
 *
 * @typedef {object} MidiPeer
 * @property {Function} [configure] - Apply `{ enable }` options to the peer.
 * @property {Function} [close] - Disable the peer and release hardware.
 */

/**
 * Test whether a value is a non-null, non-array object.
 *
 * @param {*} value - Value to inspect.
 * @returns {boolean} True for objects and class instances, false for null,
 *   arrays and primitives.
 * @private
 */
function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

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
 * Create a MIDI controller for one dispatcher.
 *
 * Initial enable state comes from `io.midi.enable` and defaults to false. The
 * controller does not open hardware during creation; configure() does that on
 * the first enable.
 *
 * @param {object} [options={}] - Controller options.
 * @param {object} [options.io] - Runtime IO configuration containing `midi`.
 * @param {MidiPeer} [options.midiPeer] - Injected peer taking precedence over
 *   the engine adapter.
 * @param {object} [options.engine] - Engine exposing configureMidi(), used to
 *   build a peer when none is injected.
 * @returns {object} Controller with `configure()`, `close()` and an `applied`
 *   getter.
 */
export function createMidiController(options = {}) {
  const configured = isObject(options.io) && isObject(options.io.midi) ? options.io.midi : {};
  let applied = { enable: configured.enable === true };
  let active = false;

  /**
   * Resolve the peer used for state changes.
   *
   * Prefers an injected object; otherwise adapts the engine's configureMidi()
   * into a peer whose close() disables MIDI. Returns null when neither source
   * is usable.
   *
   * @returns {MidiPeer|null} Resolved peer, or null when WebMIDI is unavailable.
   * @private
   */
  function target() {
    if (isObject(options.midiPeer)) {
      return options.midiPeer;
    }
    if (isObject(options.engine) && typeof options.engine.configureMidi === 'function') {
      return {
        configure: (params) => options.engine.configureMidi(params),
        close: () => options.engine.configureMidi({ enable: false }),
      };
    }
    return null;
  }

  /**
   * Apply a requested MIDI enable state.
   *
   * Enabling requires a peer with a configure() method; otherwise a
   * non-retryable `io_unavailable` error is raised. Disabling is best-effort:
   * a missing close() is ignored. The applied state is updated only after the
   * peer transition succeeds.
   *
   * @param {object} [params={}] - Parameters containing a boolean `enable`;
   *   omitted values keep the current state.
   * @returns {object} `{ applied: { enable } }` snapshot of the new state.
   * @throws {ProtocolError} With `invalid_params` for non-object params or a
   *   non-boolean `enable`, and `io_unavailable` when enabling without a peer.
   */
  function configure(params = {}) {
    if (!isObject(params)) {
      throw invalid('midi.configure params must be an object.');
    }
    const enable = params.enable === undefined ? applied.enable : params.enable;
    if (typeof enable !== 'boolean') {
      throw invalid('midi.configure enable must be a boolean.');
    }

    if (enable && !active) {
      const peer = target();
      if (!peer || typeof peer.configure !== 'function') {
        throw new ProtocolError('io_unavailable', 'WebMIDI is not available in this runtime.', false);
      }
      peer.configure({ enable: true });
      active = true;
    } else if (!enable && active) {
      target()?.close?.();
      active = false;
    }
    applied = { enable };
    return { applied: { ...applied } };
  }

  /**
   * Disable MIDI and release the peer if it is active.
   *
   * Idempotent and best-effort: a missing peer close() is ignored and calling
   * close() twice has no further effect.
   *
   * @returns {void} No value; internal state is mutated.
   */
  function close() {
    if (active) {
      target()?.close?.();
      active = false;
    }
    applied.enable = false;
  }

  return {
    configure,
    close,
    /**
     * Copy of the last applied MIDI configuration.
     *
     * @returns {object} `{ enable }` snapshot.
     */
    get applied() {
      return { ...applied };
    },
  };
}
