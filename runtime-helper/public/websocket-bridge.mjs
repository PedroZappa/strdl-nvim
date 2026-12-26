/**
 * Bounded, opt-in WebSocket signal bridge for the hidden Strudel page.
 *
 * Upstream `@strudel/websocket` exposes `websocket(addr)` as a live JSON
 * signal, but calls `new WebSocket(addr)` on arbitrary hosts, has no size
 * bounds, no connection cap and no close path. This module keeps upstream's
 * address freedom (full parity when explicitly enabled) while adding address
 * validation, message and connection bounds, bounded reconnect attempts,
 * structured logging and deterministic teardown (R-135, ADR-0076).
 *
 * @module strdl-helper/public/websocket-bridge
 */

/** Structured log code attached to WebSocket lifecycle messages. */
export const WEBSOCKET_LOG_CODE = 'websocket_event';
/** Maximum distinct WebSocket addresses kept open at once. */
export const WEBSOCKET_MAX_CONNECTIONS = 8;
/** Maximum UTF-8 bytes accepted in one WebSocket message. */
export const WEBSOCKET_MAX_MESSAGE_BYTES = 65536;
/** Maximum reconnection attempts per address after an error or close. */
export const WEBSOCKET_MAX_RECONNECTS = 5;
/** Maximum characters in one WebSocket address. */
export const WEBSOCKET_MAX_ADDR_LENGTH = 512;
/** Maximum addresses extracted from one evaluated buffer. */
export const WEBSOCKET_MAX_EXTRACTED = 16;

/**
 * Address validation result.
 *
 * @typedef {object} AddressResult
 * @property {boolean} ok - Whether the address is accepted.
 * @property {string} [url] - Normalized `ws:` or `wss:` URL when accepted.
 * @property {string} [reason] - Machine-readable rejection reason.
 */

/**
 * Message parse result.
 *
 * @typedef {object} MessageResult
 * @property {boolean} ok - Whether the message was bounded valid JSON.
 * @property {unknown} [value] - Parsed JSON value when accepted.
 * @property {string} [reason] - Machine-readable rejection reason.
 */

/**
 * Validate and normalize a WebSocket address.
 *
 * Accepts arbitrary `ws:` and `wss:` hosts (full upstream parity when
 * enabled), but rejects other protocols, embedded credentials, fragments and
 * oversized or non-string values.
 *
 * @param {unknown} addr - Candidate address string.
 * @returns {AddressResult} Validation result.
 */
export function normalizeWebsocketAddress(addr) {
  if (typeof addr !== 'string') return { ok: false, reason: 'invalid_address' };
  const trimmed = addr.trim();
  if (trimmed === '' || trimmed.length > WEBSOCKET_MAX_ADDR_LENGTH) {
    return { ok: false, reason: 'invalid_address' };
  }
  /** @type {URL} */
  let url;
  try {
    url = new URL(trimmed);
  } catch {
    return { ok: false, reason: 'invalid_address' };
  }
  if (url.protocol !== 'ws:' && url.protocol !== 'wss:') {
    return { ok: false, reason: 'invalid_scheme' };
  }
  if (url.username !== '' || url.password !== '' || url.hash !== '' || url.hostname === '') {
    return { ok: false, reason: 'invalid_address' };
  }
  return { ok: true, url: url.href };
}

/**
 * Bound and JSON-parse one WebSocket message.
 *
 * @param {unknown} data - Raw WebSocket event data.
 * @returns {MessageResult} Parsed bounded value, or a rejection reason.
 */
export function parseWebsocketMessage(data) {
  if (typeof data !== 'string'
    || new TextEncoder().encode(data).length > WEBSOCKET_MAX_MESSAGE_BYTES) {
    return { ok: false, reason: 'message_too_large' };
  }
  try {
    const value = JSON.parse(data);
    if (new TextEncoder().encode(JSON.stringify(value) ?? '').length > WEBSOCKET_MAX_MESSAGE_BYTES) {
      return { ok: false, reason: 'message_too_large' };
    }
    return { ok: true, value };
  } catch {
    return { ok: false, reason: 'invalid_json' };
  }
}

/**
 * Extract literal `websocket('...')` addresses from user source code.
 *
 * Used to close sockets whose pattern no longer appears in a newly evaluated
 * buffer. Quoted strings and line/block comments are masked so commented-out
 * addresses are never extracted.
 *
 * @param {string} code - Evaluated source text.
 * @returns {string[]} Up to WEBSOCKET_MAX_EXTRACTED literal addresses.
 */
export function extractWebsocketAddresses(code) {
  if (typeof code !== 'string') return [];
  const chars = code.split('');
  /** @type {Array<[number, number]>} */
  const stringRanges = [];
  let quote = '';
  let stringStart = 0;
  for (let index = 0; index < code.length; index += 1) {
    const ch = code[index];
    const next = code[index + 1];
    if (quote) {
      if (ch === '\\') { index += 1; continue; }
      if (ch === quote) { stringRanges.push([stringStart, index]); quote = ''; }
      continue;
    }
    if (ch === '"' || ch === "'" || ch === '`') { quote = ch; stringStart = index; continue; }
    if (ch === '/' && next === '/') {
      while (index < code.length && code[index] !== '\n') { chars[index] = ' '; index += 1; }
      index -= 1;
    } else if (ch === '/' && next === '*') {
      chars[index] = ' '; chars[index + 1] = ' ';
      index += 2;
      while (index < code.length && !(code[index] === '*' && code[index + 1] === '/')) {
        if (code[index] !== '\n') chars[index] = ' ';
        index += 1;
      }
      if (index < code.length) { chars[index] = ' '; chars[index + 1] = ' '; index += 1; }
    }
  }
  const masked = chars.join('');
  const found = [];
  const pattern = /\bwebsocket\s*\(\s*(['"])([^'"]+)\1/g;
  let match = pattern.exec(masked);
  while (match && found.length < WEBSOCKET_MAX_EXTRACTED) {
    const inString = stringRanges.some(([from, to]) =>
      match && match.index >= from && match.index <= to);
    if (!inString) found.push(match[2].slice(0, WEBSOCKET_MAX_ADDR_LENGTH));
    match = pattern.exec(masked);
  }
  return found;
}

/**
 * Build the fail-loud policy error for a rejected `websocket()` call.
 *
 * @param {boolean} enabled - Whether WebSocket sources are opted in.
 * @param {string} [reason] - Specific validation failure reason.
 * @returns {string} Actionable error message naming ADR-0076.
 */
export function websocketPolicyError(enabled, reason) {
  if (!enabled) {
    return 'websocket() is disabled by policy (ADR-0076); set '
      + 'runtime.network.websocket = true to allow external WebSocket sources';
  }
  if (reason === 'invalid_scheme') {
    return 'websocket() address must use ws: or wss: (ADR-0076)';
  }
  return `websocket() address rejected: ${reason || 'invalid_address'} (ADR-0076)`;
}

/**
 * Options accepted by createWebsocketRegistry().
 *
 * @typedef {object} WebsocketRegistryOptions
 * @property {boolean} enabled - Whether sockets may be opened.
 * @property {Callable} WebSocketCtor - Socket factory seam.
 * @property {Callable} signal - Upstream `signal` factory.
 * @property {Callable} log - Bounded structured log sink.
 */

/**
 * Registry handle returned by createWebsocketRegistry().
 *
 * @typedef {object} WebsocketRegistry
 * @property {Callable} websocket - Eval-scope `websocket(addr)`.
 * @property {Callable} closeAll - Close all sockets and clear state.
 * @property {Callable} retainOnly - Close sockets not in a set of addresses.
 * @property {Callable} status - Bounded snapshot of active connections.
 */

/**
 * Create a bounded WebSocket registry with upstream `websocket(addr)` parity.
 *
 * @param {WebsocketRegistryOptions} options - Runtime seams and policy flag.
 * @returns {WebsocketRegistry} Bounded eval-scope bridge and teardown helpers.
 */
export function createWebsocketRegistry(options) {
  const enabled = options.enabled === true;
  const WebSocketCtor = /** @type {function(string): object} */ (options.WebSocketCtor);
  const signal = /** @type {function(Callable): object} */ (options.signal);
  const logDetail = /** @type {function(object): void} */ (options.log);
  /** @type {Map<string, object>} */
  const sockets = new Map();
  /** @type {Map<string, unknown>} */
  const values = new Map();
  /** @type {Map<string, number>} */
  const retries = new Map();
  /** @type {Map<string, object>} */
  const timers = new Map();
  /** @type {Map<string, number>} */
  const generations = new Map();
  /** @type {Set<string>} */
  const closing = new Set();

  /**
   * Emit one bounded structured lifecycle log line without query secrets.
   *
   * @param {string} action - Short lifecycle action name.
   * @param {string} url - Normalized WebSocket URL.
   * @returns {void} No return value.
   * @private
   */
  const emitLog = (action, url) => {
    const safe = url.replace(/[?#].*$/, '').slice(0, WEBSOCKET_MAX_ADDR_LENGTH);
    logDetail({
      level: 'info',
      message: `[websocket] ${action} ${safe}`,
      data: { code: WEBSOCKET_LOG_CODE, action },
    });
  };

  /**
   * Close and forget one address without scheduling a reconnect.
   *
   * @param {string} url - Normalized WebSocket URL.
   * @returns {void} No return value.
   * @private
   */
  const closeOne = (url) => {
    const timer = timers.get(url);
    if (timer && typeof /** @type {{clear?: Callable}} */ (timer).clear === 'function') {
      /** @type {{clear: Callable}} */ (timer).clear();
    }
    timers.delete(url);
    const ws = /** @type {{close?: Callable}} */ (sockets.get(url) || {});
    sockets.delete(url);
    values.delete(url);
    retries.delete(url);
    generations.set(url, (generations.get(url) || 0) + 1);
    if (typeof ws.close === 'function') {
      closing.add(url);
      ws.close();
    }
  };

  /**
   * Open or reuse a bounded WebSocket for one validated address.
   *
   * @param {unknown} addr - Candidate address string.
   * @returns {object} Upstream-compatible signal pattern.
   * @throws {Error} When disabled, invalid or at the connection cap.
   */
  const websocket = (addr) => {
    const checked = normalizeWebsocketAddress(addr);
    if (!checked.ok) throw new Error(websocketPolicyError(enabled, checked.reason));
    if (!enabled) throw new Error(websocketPolicyError(false));
    const url = /** @type {string} */ (checked.url);
    if (!sockets.has(url) && sockets.size >= WEBSOCKET_MAX_CONNECTIONS) {
      throw new Error(`websocket() connection cap reached (${WEBSOCKET_MAX_CONNECTIONS}); `
        + 'stop or re-evaluate to close unused sockets (ADR-0076)');
    }
    if (!sockets.has(url)) {
      /** @type {object} */
      const ws = WebSocketCtor(url);
      sockets.set(url, ws);
      retries.set(url, 0);
      const generation = (generations.get(url) || 0) + 1;
      generations.set(url, generation);
      /**
       * Schedule a bounded reconnect after an unexpected error or close.
       *
       * @returns {void} No return value.
       * @private
       */
      const scheduleReconnect = () => {
        sockets.delete(url);
        const count = retries.get(url) || 0;
        if (count >= WEBSOCKET_MAX_RECONNECTS) {
          emitLog('reconnect_limit', url);
          return;
        }
        retries.set(url, count + 1);
        const timer = setTimeout(() => {
          timers.delete(url);
          if (sockets.has(url) || retries.get(url) === undefined) return;
          try {
            const next = WebSocketCtor(url);
            sockets.set(url, next);
            const nextGeneration = (generations.get(url) || 0) + 1;
            generations.set(url, nextGeneration);
            attach(next, nextGeneration);
            emitLog('reconnected', url);
          } catch {
            emitLog('reconnect_failed', url);
          }
        }, 250);
        timers.set(url, timer);
      };
      /**
       * Attach bounded lifecycle listeners to one socket generation.
       *
       * @param {object} socket - WebSocket instance with addEventListener.
       * @param {number} socketGeneration - Generation token for this socket.
       * @returns {void} No return value.
       * @private
       */
      const attach = (socket, socketGeneration) => {
        if (typeof /** @type {{addEventListener?: Callable}} */ (socket).addEventListener !== 'function') {
          return;
        }
        /**
         * Report whether this socket is still the registered generation.
         *
         * @returns {boolean} True for live events from the current socket.
         * @private
         */
        const current = () => generations.get(url) === socketGeneration
          && sockets.get(url) === socket;
        /** @type {{addEventListener: Callable}} */ (socket).addEventListener('open', () => {
          if (!current()) return;
          retries.set(url, 0);
          emitLog('connected', url);
        });
        /** @type {{addEventListener: Callable}} */ (socket).addEventListener('message',
          /** @param {object} event @returns {void} */
          (event) => {
            if (!current()) return;
            const parsed = parseWebsocketMessage(/** @type {{data?: unknown}} */ (event || {}).data);
            if (!parsed.ok) {
              emitLog(parsed.reason === 'message_too_large' ? 'message_too_large' : 'invalid_json', url);
              return;
            }
            values.set(url, parsed.value);
          });
        /** @type {{addEventListener: Callable}} */ (socket).addEventListener('close', () => {
          const intentional = closing.has(url);
          if (intentional) closing.delete(url);
          emitLog('disconnected', url);
          if (!intentional) scheduleReconnect();
        });
        /** @type {{addEventListener: Callable}} */ (socket).addEventListener('error', () => {
          if (!current()) return;
          emitLog('failed', url);
        });
      };
      attach(ws, generation);
      emitLog('connecting', url);
    }
    return signal(() => values.get(url) ?? {});
  };

  /**
   * Close all active sockets and clear cached values and reconnect state.
   *
   * @returns {void} No return value.
   */
  const closeAll = () => {
    const all = new Set([...sockets.keys(), ...timers.keys(), ...retries.keys()]);
    for (const url of all) closeOne(url);
    retries.clear();
  };

  /**
   * Close sockets no longer referenced by a newly evaluated buffer.
   *
   * @param {string[]} addresses - Literal addresses found in the new code.
   * @returns {void} No return value.
   */
  const retainOnly = (addresses) => {
    const keep = new Set();
    for (const addr of addresses) {
      const checked = normalizeWebsocketAddress(addr);
      if (checked.ok) keep.add(/** @type {string} */ (checked.url));
    }
    const all = new Set([...sockets.keys(), ...timers.keys(), ...retries.keys()]);
    for (const url of all) {
      if (!keep.has(url)) closeOne(url);
    }
  };

  /**
   * Report a bounded status snapshot.
   *
   * @returns {{enabled: boolean, connections: number, values: number}} Status.
   */
  const status = () => ({
    enabled, connections: sockets.size, values: values.size,
  });

  return { websocket, closeAll, retainOnly, status };
}
