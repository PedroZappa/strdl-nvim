/**
 * Local in-memory OSC test peer for the runtime-helper I/O layer.
 *
 * Provides the minimal `connect` / `send` / `close` surface the helper expects
 * from an OSC peer and records every operation instead of performing real
 * network I/O. No UDP socket, OSC daemon or external service is used, so tests
 * remain offline and deterministic. The recorded `attempts`, `messages` and
 * `closed` fields let tests assert that the helper connects and sends only when
 * OSC is explicitly enabled and that the configured host and port reach the
 * peer unchanged.
 *
 * @module tests/harness/osc_peer
 */

/**
 * Create a fresh recording OSC peer.
 *
 * The returned object mirrors the OSC peer contract consumed by the helper's
 * I/O dispatcher and starts with empty `attempts` and `messages` arrays and a
 * `closed` count of zero, keeping test cases isolated. Every call is captured
 * for later assertions; no real OSC transport is created.
 *
 * @returns {{attempts: Array<{host: string, port: number}>, messages: Array<{host: string, port: number, message: *}>, closed: number, connect: Function, reset: Function}} Recording peer instance.
 */
export function createOscPeer() {
  const peer = {
    attempts: [],
    messages: [],
    closed: 0,
  };

  /**
   * Record a connection attempt and return a stub connection handle.
   *
   * Appends `{ host, port }` to `attempts` and returns a handle whose `send` and
   * `close` methods record calls back onto this peer. No socket is opened. The
   * arguments are stored exactly as received so tests can verify the values
   * forwarded by `osc.configure`.
   *
   * @param {string} host - Destination host requested by the helper.
   * @param {number} port - Destination port requested by the helper.
   * @returns {{send: Function, close: Function}} Stub connection handle.
   */
  peer.connect = (host, port) => {
    peer.attempts.push({ host, port });
    return {
      /**
       * Record one outbound OSC message together with its destination.
       *
       * Appends `{ host, port, message }` to `messages`, using the destination
       * captured by the enclosing `connect()` call. The message is stored by
       * reference; nothing is serialised or transmitted.
       *
       * @param {*} message - OSC message value supplied by the helper.
       * @returns {void}
       */
      send(message) {
        peer.messages.push({ host, port, message });
      },
      /**
       * Record a connection close by incrementing the `closed` counter.
       *
       * @returns {void}
       */
      close() {
        peer.closed += 1;
      },
    };
  };

  /**
   * Clear all recorded state so the peer can be reused by another test.
   *
   * Empties `attempts` and `messages` and resets `closed` to zero. This mutates
   * the peer in place and returns nothing.
   *
   * @returns {void}
   */
  peer.reset = () => {
    peer.attempts = [];
    peer.messages = [];
    peer.closed = 0;
  };

  return peer;
}

/**
 * Default-export alias for createOscPeer.
 *
 * Lets callers import the factory either by name or as the module default
 * without changing behaviour.
 *
 * @see createOscPeer
 */
export default createOscPeer;
