import { ProtocolError } from './protocol.mjs';

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function invalid(message) {
  return new ProtocolError('invalid_params', message, false);
}

export function createMidiController(options = {}) {
  const configured = isObject(options.io) && isObject(options.io.midi) ? options.io.midi : {};
  let applied = { enable: configured.enable === true };
  let active = false;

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
    get applied() {
      return { ...applied };
    },
  };
}
