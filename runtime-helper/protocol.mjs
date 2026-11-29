export const VERSION = 'strdl/1';

export class ProtocolError extends Error {
  constructor(code, message, retryable = false) {
    super(message);
    this.name = 'ProtocolError';
    this.code = code;
    this.retryable = retryable === true;
  }
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

export function request(id, method, params = {}) {
  if (!Number.isInteger(id)) {
    throw new TypeError('protocol request id must be an integer');
  }
  if (typeof method !== 'string' || method.length === 0) {
    throw new TypeError('protocol request method must be a non-empty string');
  }
  return { version: VERSION, id, method, params: isObject(params) ? params : {} };
}

export function success(id, result = {}) {
  return { version: VERSION, id, ok: true, result: isObject(result) ? result : {} };
}

export function failure(id, code, message, retryable = false) {
  return {
    version: VERSION,
    id,
    ok: false,
    error: { code, message, retryable: retryable === true },
  };
}

export function event(name, params = {}) {
  if (typeof name !== 'string' || name.length === 0) {
    throw new TypeError('protocol event name must be a non-empty string');
  }
  return { version: VERSION, event: name, params: isObject(params) ? params : {} };
}

export function decode(line) {
  if (typeof line !== 'string' || line.length === 0) {
    throw new ProtocolError('malformed_message', 'expected a non-empty JSON line', false);
  }
  let value;
  try {
    value = JSON.parse(line);
  } catch (error) {
    throw new ProtocolError('malformed_message', `invalid JSON: ${error.message}`, false);
  }
  if (!isObject(value)) {
    throw new ProtocolError('malformed_message', 'expected a JSON object', false);
  }
  return value;
}

export function assertVersion(message) {
  if (!isObject(message)) {
    throw new ProtocolError('malformed_message', 'expected a JSON object', false);
  }
  if (message.version !== VERSION) {
    throw new ProtocolError('protocol_version_mismatch', `Expected ${VERSION}.`, false);
  }
  return message;
}

export function isRequest(message) {
  return isObject(message)
    && Number.isInteger(message.id)
    && typeof message.method === 'string'
    && message.method.length > 0;
}

export function errorInfo(value) {
  if (value instanceof ProtocolError) {
    return { code: value.code, message: value.message, retryable: value.retryable };
  }
  return {
    code: value?.code ?? 'protocol_error',
    message: value?.message ?? String(value),
    retryable: value?.retryable === true,
  };
}

export function serialize(message) {
  return `${JSON.stringify(message)}\n`;
}
