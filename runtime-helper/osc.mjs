import { ProtocolError } from './protocol.mjs';

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function invalid(message) {
  return new ProtocolError('invalid_params', message, false);
}

function websocketPeer(host, port) {
  if (typeof WebSocket !== 'function') {
    throw new ProtocolError('io_unavailable', 'This Node runtime has no WebSocket client.', false);
  }
  const socket = new WebSocket(`ws://${host}:${port}`);
  socket.addEventListener?.('error', () => {});
  return {
    send(message) {
      if (socket.readyState !== 1) {
        throw new ProtocolError('io_unavailable', 'The OSC socket is not open.', true);
      }
      socket.send(typeof message === 'string' ? message : JSON.stringify(message));
    },
    close() {
      if (socket.readyState === 0 || socket.readyState === 1) {
        socket.close();
      }
    },
  };
}

export function createOscController(options = {}) {
  const configured = isObject(options.io) && isObject(options.io.osc) ? options.io.osc : {};
  let applied = {
    enable: configured.enable === true,
    host: typeof configured.host === 'string' && configured.host.length > 0
      ? configured.host
      : '127.0.0.1',
    port: Number.isInteger(configured.port) ? configured.port : 8080,
  };
  let peer = null;

  const peerFactory = typeof options.oscPeerFactory === 'function'
    ? options.oscPeerFactory
    : (isObject(options.oscPeer) && typeof options.oscPeer.connect === 'function'
      ? (host, port) => options.oscPeer.connect(host, port)
      : websocketPeer);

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
      if (typeof params.host !== 'string' || params.host.length === 0) {
        throw invalid('osc.configure host must be a non-empty string.');
      }
      next.host = params.host;
    }
    if (params.port !== undefined) {
      if (!Number.isInteger(params.port) || params.port < 1 || params.port > 65535) {
        throw invalid('osc.configure port must be an integer between 1 and 65535.');
      }
      next.port = params.port;
    }

    if (next.enable && !peer) {
      peer = peerFactory(next.host, next.port);
    } else if (!next.enable && peer) {
      peer.close?.();
      peer = null;
    }
    applied = next;
    return { applied: { ...applied } };
  }

  function send(message) {
    if (!applied.enable || !peer || typeof peer.send !== 'function') {
      throw new ProtocolError('io_disabled', 'OSC output is disabled.', false);
    }
    peer.send(message);
    return { sent: true };
  }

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
    get applied() {
      return { ...applied };
    },
  };
}
