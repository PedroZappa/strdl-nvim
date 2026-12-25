/**
 * Optional OSC output controller for the runtime helper.
 *
 * createOscController() validates enable/host/port configuration and lazily
 * opens a transport: a WebSocket to `ws://host:port` by default, or an injected
 * peer/factory. Sending is refused unless OSC is enabled and an open peer
 * exists. No network connection is made during controller creation.
 *
 * @module strdl-helper/osc
 */

import { ProtocolError } from './protocol.mjs';

/**
 * Minimal OSC peer contract required by this controller.
 *
 * @typedef {object} OscPeer
 * @property {Callable} [send] - Transmit a string or JSON-serialisable message.
 * @property {Callable} [close] - Close the underlying connection.
 */

/**
 * Runtime IO configuration relevant to OSC output.
 *
 * @typedef {object} OscIoConfig
 * @property {{enable?: unknown, host?: unknown, port?: unknown}} [osc] - OSC
 *   output configuration.
 */

/**
 * Injectable peer adapter exposing connect(host, port).
 *
 * @typedef {object} OscPeerAdapter
 * @property {Callable} connect - Open a peer for the given host and port.
 */

/**
 * Parameters accepted by configure().
 *
 * @typedef {object} OscConfigureParams
 * @property {unknown} [enable] - Requested OSC enable state.
 * @property {unknown} [host] - Target hostname.
 * @property {unknown} [port] - Target TCP port.
 */

/**
 * Options accepted by createOscController().
 *
 * @typedef {object} OscControllerOptions
 * @property {OscIoConfig} [io] - Runtime IO configuration containing `osc`.
 * @property {Callable} [oscPeerFactory] - Factory receiving host and port.
 * @property {OscPeerAdapter} [oscPeer] - Peer exposing connect(host, port).
 * @property {function(string): void} [onPeerError] - Optional peer error sink.
 */

/**
 * Test whether a value is a non-null, non-array object.
 *
 * @param {unknown} value - Value to inspect.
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
 * Validate an OSC host and build its canonical WebSocket URL.
 *
 * Rejects URL syntax (`@`, `/`, `?`, `#`, whitespace, embedded ports) so the
 * configured host and port cannot be redirected by URL parsing. IPv6 literals
 * are accepted in bracketed or bare form and normalized for WS URLs.
 *
 * @param {unknown} host - Candidate hostname or IP literal.
 * @param {number} [port=8080] - Integer TCP port paired with the host.
 * @returns {string} Canonical `ws://host:port` URL.
 * @throws {ProtocolError} With `invalid_params` when the host is malformed.
 */
export function oscWebSocketUrl(host, port = 8080) {
  if (typeof host !== 'string' || host.length === 0
    || /[\s@/?#\\]/.test(host)) {
    throw invalid('osc.host must be a bare hostname or IP address.');
  }
  const bare = host.startsWith('[') && host.endsWith(']')
    ? host.slice(1, -1) : host;
  const urlHost = bare.includes(':') ? `[${bare}]` : bare;
  let url;
  try {
    url = new URL(`ws://${urlHost}:${port}`);
  } catch {
    throw invalid('osc.host must be a bare hostname or IP address.');
  }
  if (url.username !== '' || url.password !== '' || url.pathname !== '/'
    || url.search !== '' || url.hash !== '' || Number(url.port) !== port) {
    throw invalid('osc.host must be a bare hostname or IP address.');
  }
  const parsed = url.hostname.startsWith('[')
    ? url.hostname.slice(1, -1) : url.hostname;
  if (parsed.toLowerCase() !== bare.toLowerCase()) {
    throw invalid('osc.host must be a bare hostname or IP address.');
  }
  return `ws://${urlHost}:${port}`;
}

/**
 * Build an OSC peer backed by a global WebSocket connection.
 *
 * A socket is opened immediately to the validated `ws://host:port` URL and its
 * `error` event is observed so a connection failure does not become an unhandled
 * error and is reported through `onError` when supplied. Strings are sent
 * verbatim and other values are JSON-encoded. Closing is a no-op if the socket
 * is already closing or closed.
 *
 * @param {string} host - Target hostname.
 * @param {number} port - Target TCP port.
 * @param {function(string): void} [onError] - Optional connection error sink.
 * @returns {OscPeer} Peer with `send()` and `close()` methods.
 * @throws {ProtocolError} With `invalid_params` for a malformed host,
 *   `io_unavailable` when WebSocket is unavailable, or when send() is attempted
 *   before the socket reaches OPEN state.
 * @private
 */
function websocketPeer(host, port, onError) {
  if (typeof WebSocket !== 'function') {
    throw new ProtocolError('io_unavailable', 'This Node runtime has no WebSocket client.', false);
  }
  const socket = new WebSocket(oscWebSocketUrl(host, port));
  socket.addEventListener?.('error',
    /** @param {Event & {message?: string}} error @returns {void} */
    (error) => {
      if (typeof onError === 'function') {
        onError(`OSC WebSocket connection failed: ${error?.message ?? 'connection error'}`);
      }
    });
  return {
    /**
     * Send a message once the socket is open.
     *
     * @param {string|object} message - String or JSON-serialisable payload.
     * @returns {void} No value; transmission is a side effect.
     * @throws {ProtocolError} With retryable `io_unavailable` if not open.
     */
    send(message) {
      if (socket.readyState !== 1) {
        throw new ProtocolError('io_unavailable', 'The OSC socket is not open.', true);
      }
      socket.send(typeof message === 'string' ? message : JSON.stringify(message));
    },
    /**
     * Close the socket if it is connecting or open.
     *
     * @returns {void} No value; the socket close is a side effect.
     */
    close() {
      if (socket.readyState === 0 || socket.readyState === 1) {
        socket.close();
      }
    },
  };
}

/**
 * Create an OSC controller for one dispatcher.
 *
 * Initial configuration comes from `io.osc` with loopback defaults. A peer
 * factory is chosen in this order: an injected `oscPeerFactory`, an injected
 * `oscPeer.connect()` adapter, or websocketPeer(). Configured values are
 * validated before a connection is opened; no socket is created until enable
 * becomes true.
 *
 * @param {OscControllerOptions} [options={}] - Controller options: `io` holds
 *   OSC configuration, and `oscPeerFactory` or `oscPeer` overrides the default
 *   WebSocket transport.
 * @returns {object} Controller with `configure()`, `send()`, `close()` and an
 *   `applied` getter.
 */
export function createOscController(options = {}) {
  const io = options.io;
  const configured = /** @type {{enable?: unknown, host?: unknown, port?: unknown}} */ (
    io && isObject(io.osc) ? io.osc : {});
  let applied = {
    enable: configured.enable === true,
    host: typeof configured.host === 'string' && configured.host.length > 0
      ? configured.host
      : '127.0.0.1',
    port: Number.isInteger(configured.port) ? /** @type {number} */ (configured.port) : 8080,
  };
  /** @type {OscPeer|null} */
  let peer = null;

  const oscPeer = options.oscPeer;
  /**
   * Open a peer through the injected adapter.
   *
   * @param {string} host - Target hostname.
   * @param {number} port - Target TCP port.
   * @returns {unknown} Peer returned by the injected adapter.
   */
  const connectPeer = (host, port) => /** @type {OscPeerAdapter} */ (oscPeer).connect(host, port);
  /**
   * Open a default WebSocket OSC peer with the optional error sink.
   *
   * @param {string} host - Target hostname.
   * @param {number} port - Target TCP port.
   * @returns {unknown} Peer created by websocketPeer().
   * @private
   */
  const defaultPeerFactory = (host, port) => websocketPeer(host, port, options.onPeerError);
  const peerFactory = typeof options.oscPeerFactory === 'function'
    ? options.oscPeerFactory
    : (oscPeer && typeof oscPeer.connect === 'function' ? connectPeer : defaultPeerFactory);

  /**
   * Validate and apply OSC configuration, opening or closing the peer.
   *
   * Omitted fields keep their current values. Enabling with no peer opens one
   * using the resolved factory; disabling closes an existing peer. The applied
   * snapshot is updated only after validation succeeds.
   *
   * @param {OscConfigureParams} [params={}] - Parameters containing optional
   *   `enable`, `host` and `port`.
   * @returns {object} `{ applied: { enable, host, port } }` snapshot.
   * @throws {ProtocolError} With `invalid_params` when a field is malformed;
   *   peer-construction errors propagate from the factory.
   */
  function configure(params = {}) {
    if (!isObject(params)) {
      throw invalid('osc.configure params must be an object.');
    }
    const next = { ...applied };
    if (params.enable !== undefined) {
      if (typeof params.enable !== 'boolean') {
        throw invalid('osc.configure enable must be a boolean.');
      }
      next.enable = params.enable;
    }
    if (params.host !== undefined) {
      next.host = /** @type {string} */ (params.host);
    }
    if (params.port !== undefined) {
      const port = params.port;
      if (typeof port !== 'number' || !Number.isInteger(port) || port < 1 || port > 65535) {
        throw invalid('osc.configure port must be an integer between 1 and 65535.');
      }
      next.port = port;
    }
    oscWebSocketUrl(next.host, next.port);

    if (next.enable && !peer) {
      peer = /** @type {OscPeer} */ (peerFactory(next.host, next.port));
    } else if (!next.enable && peer) {
      peer.close?.();
      peer = null;
    }
    applied = next;
    return { applied: { ...applied } };
  }

  /**
   * Send one message through the active OSC peer.
   *
   * @param {string|object} message - String or JSON-serialisable payload.
   * @returns {object} `{ sent: true }` after the peer accepts the message.
   * @throws {ProtocolError} With non-retryable `io_disabled` when OSC is off or
   *   no send-capable peer exists; peer failures propagate.
   */
  function send(message) {
    if (!applied.enable || !peer || typeof peer.send !== 'function') {
      throw new ProtocolError('io_disabled', 'OSC output is disabled.', false);
    }
    peer.send(message);
    return { sent: true };
  }

  /**
   * Close the peer if present and mark OSC disabled.
   *
   * Idempotent and best-effort: a missing peer close() is ignored.
   *
   * @returns {void} No value; internal state is mutated.
   */
  function close() {
    if (peer) {
      peer.close?.();
      peer = null;
    }
    applied.enable = false;
  }

  return {
    configure,
    send,
    close,
    /**
     * Copy of the last applied OSC configuration.
     *
     * @returns {object} `{ enable, host, port }` snapshot.
     */
    get applied() {
      return { ...applied };
    },
  };
}
