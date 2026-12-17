/**
 * Wire protocol for the strdl.nvim <-> hidden-helper channel.
 *
 * Builders in this module only construct, validate and normalise plain
 * objects; they never transport them. Every envelope carries
 * `version: 'strdl/1'` and travels as one newline-delimited JSON line, so both
 * ends share a single contract. Malformed or version-mismatched input fails
 * loudly with ProtocolError rather than being guessed at.
 *
 * @module strdl-helper/protocol
 */

/**
 * Normalised protocol error descriptor.
 *
 * Shared by `failure()` envelopes, `errorInfo()` results and ProtocolError
 * instances so the same shape is used on both sides of the channel.
 *
 * @typedef {object} ErrorInfo
 * @property {string} code - Machine-readable error code.
 * @property {string} message - Human-readable explanation.
 * @property {boolean} retryable - Whether a later retry may succeed.
 */

/**
 * Version tag attached to every envelope this module builds.
 *
 * Peers must reject any other value; use assertVersion() on incoming messages
 * to enforce the contract.
 */
export const VERSION = 'strdl/1';

/**
 * Error type for malformed or version-incompatible protocol messages.
 *
 * Extends the built-in Error with a stable machine-readable `code` and a
 * strictly boolean `retryable` hint. Pass an instance to errorInfo() to recover
 * the full descriptor for a failure envelope.
 *
 * @param {string} code - Machine-readable error code.
 * @param {string} message - Human-readable explanation, also the Error message.
 * @param {boolean} [retryable=false] - Hint that a later retry may succeed;
 *   only the literal `true` is preserved.
 */
export class ProtocolError extends Error {
  /**
   * Initialise a protocol error and its descriptor fields.
   *
   * Delegates the message to the base Error constructor (which captures the
   * stack), pins `name` to `'ProtocolError'`, and coerces `retryable` with a
   * strict `=== true` check so any other value becomes `false`.
   *
   * @param {string} code - Machine-readable error code.
   * @param {string} message - Human-readable explanation used as the Error
   *   message.
   * @param {boolean} [retryable=false] - Only a literal `true` is preserved.
   */
  constructor(code, message, retryable = false) {
    super(message);
    this.name = 'ProtocolError';
    this.code = code;
    this.retryable = retryable === true;
  }
}

/**
 * Test whether a value is a non-null, non-array object.
 *
 * Accepts class instances and other objects; `null`, arrays and primitives
 * return `false`. Used to sanitise caller-supplied `params` and `result` before
 * they are placed on the wire.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True when the value is an object that is neither null nor
 *   an array.
 * @private
 */
function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Build a request envelope.
 *
 * Validates the identifier and method before constructing the envelope, so a
 * malformed request never reaches the transport. Non-object `params` (including
 * `null` and arrays) are replaced with an empty object; no clone is made, so a
 * valid object is reused by reference.
 *
 * @param {number} id - Integer request identifier.
 * @param {string} method - Non-empty method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {{version: string, id: number, method: string, params: object}}
 *   Request envelope.
 * @throws {TypeError} If `id` is not an integer or `method` is not a non-empty
 *   string.
 */
export function request(id, method, params = {}) {
  if (!Number.isInteger(id)) {
    throw new TypeError('protocol request id must be an integer');
  }
  if (typeof method !== 'string' || method.length === 0) {
    throw new TypeError('protocol request method must be a non-empty string');
  }
  return { version: VERSION, id, method, params: isObject(params) ? params : {} };
}

/**
 * Build a successful response envelope.
 *
 * Pairs the request `id` with a result object. Non-object `result` values
 * (including `null` and arrays) are replaced with an empty object and a valid
 * object is reused without cloning. The identifier is not validated.
 *
 * @param {number} id - Identifier of the request being answered.
 * @param {object} [result={}] - JSON-serialisable result payload.
 * @returns {{version: string, id: number, ok: boolean, result: object}}
 *   Success envelope with `ok: true`.
 */
export function success(id, result = {}) {
  return { version: VERSION, id, ok: true, result: isObject(result) ? result : {} };
}

/**
 * Build a failed response envelope.
 *
 * Wraps the error description under `error` using the shared ErrorInfo shape.
 * `retryable` is strictly coerced: only a literal `true` becomes `true`. The
 * `code` and `message` values are passed through unchanged and are not
 * validated.
 *
 * @param {number} id - Identifier of the request being answered.
 * @param {string} code - Machine-readable error code.
 * @param {string} message - Human-readable explanation.
 * @param {boolean} [retryable=false] - Whether a later retry may succeed.
 * @returns {{version: string, id: number, ok: boolean, error: ErrorInfo}}
 *   Failure envelope with `ok: false`.
 */
export function failure(id, code, message, retryable = false) {
  return {
    version: VERSION,
    id,
    ok: false,
    error: { code, message, retryable: retryable === true },
  };
}

/**
 * Build an event envelope.
 *
 * Events carry a name instead of an `id`. Validates that the name is a non-empty
 * string; non-object `params` (including `null` and arrays) are replaced with an
 * empty object and a valid object is reused by reference.
 *
 * @param {string} name - Non-empty event name.
 * @param {object} [params={}] - JSON-serialisable event parameters.
 * @returns {{version: string, event: string, params: object}} Event envelope.
 * @throws {TypeError} If `name` is not a non-empty string.
 */
export function event(name, params = {}) {
  if (typeof name !== 'string' || name.length === 0) {
    throw new TypeError('protocol event name must be a non-empty string');
  }
  return { version: VERSION, event: name, params: isObject(params) ? params : {} };
}

/**
 * Decode one newline-delimited JSON line into a message object.
 *
 * Accepts only a non-empty string that parses to a JSON object; arrays,
 * primitives and invalid JSON are reported as protocol errors. This function
 * does not check the version field — call assertVersion() afterwards to enforce
 * it. No fields are filtered or transformed.
 *
 * @param {string} line - Single JSON line, without the trailing newline.
 * @returns {object} Parsed message object.
 * @throws {ProtocolError} With code `malformed_message` when `line` is empty or
 *   not a string, contains invalid JSON, or parses to a non-object value.
 */
export function decode(line) {
  if (typeof line !== 'string' || line.length === 0) {
    throw new ProtocolError('malformed_message', 'expected a non-empty JSON line', false);
  }
  let value;
  try {
    value = JSON.parse(line);
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new ProtocolError('malformed_message', `invalid JSON: ${detail}`, false);
  }
  if (!isObject(value)) {
    throw new ProtocolError('malformed_message', 'expected a JSON object', false);
  }
  return value;
}

/**
 * Assert that a decoded message is an object carrying the current version.
 *
 * Returns the very same object on success, so callers can chain the check.
 * Rejects unknown versions rather than assuming compatibility with them.
 *
 * @param {Record<string, unknown>} message - Message object to validate.
 * @returns {object} The input `message`, unchanged.
 * @throws {ProtocolError} With `malformed_message` when `message` is not an
 *   object, or `protocol_version_mismatch` when `message.version` differs from
 *   VERSION.
 */
export function assertVersion(message) {
  if (!isObject(message)) {
    throw new ProtocolError('malformed_message', 'expected a JSON object', false);
  }
  if (message.version !== VERSION) {
    throw new ProtocolError('protocol_version_mismatch', `Expected ${VERSION}.`, false);
  }
  return message;
}

/**
 * Test whether a message has the shape of a request.
 *
 * Checks only that the value is an object with an integer `id` and a non-empty
 * string `method`; the version field and any other fields are not inspected.
 * Use assertVersion() first when the version must be enforced.
 *
 * @param {unknown} message - Candidate message value.
 * @returns {boolean} True when the value has a request-shaped `id` and
 *   `method`.
 */
export function isRequest(message) {
  if (!isObject(message)) {
    return false;
  }
  const candidate = /** @type {{id?: unknown, method?: unknown}} */ (message);
  return Number.isInteger(candidate.id)
    && typeof candidate.method === 'string'
    && candidate.method.length > 0;
}

/**
 * Normalise any thrown value into the shared error descriptor shape.
 *
 * For ProtocolError instances the stored `code`, `message` and `retryable` are
 * copied. Other values are read defensively: a missing `code` falls back to
 * `'protocol_error'` and a missing `message` falls back to `String(value)`,
 * which yields `'null'` or `'undefined'` for those inputs. `retryable` is true
 * only for a literal `true`. The function never throws, even for `null`.
 *
 * @param {unknown} value - Caught error or other value to describe.
 * @returns {ErrorInfo} Descriptor safe to embed in a failure envelope.
 */
export function errorInfo(value) {
  if (value instanceof ProtocolError) {
    return { code: value.code, message: value.message, retryable: value.retryable };
  }
  const candidate = /** @type {{code?: string, message?: string, retryable?: unknown}|null|undefined} */ (value);
  return {
    code: candidate?.code ?? 'protocol_error',
    message: candidate?.message ?? String(value),
    retryable: candidate?.retryable === true,
  };
}

/**
 * Encode a message as one newline-delimited JSON line for the transport.
 *
 * Appends exactly one `\n` terminator; the caller is responsible for framing
 * the resulting string on the channel. No validation or cloning is applied, so
 * values that JSON.stringify() cannot handle propagate their errors.
 *
 * @param {object} message - Message object to encode.
 * @returns {string} JSON text followed by a single newline.
 * @throws {TypeError} If the message contains circular references or BigInt
 *   values that JSON.stringify() rejects.
 */
export function serialize(message) {
  return `${JSON.stringify(message)}\n`;
}
