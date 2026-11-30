import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { ProtocolError } from './protocol.mjs';

const KINDS = ['wav', 'png', 'events'];
const SAFE_EVENT_FIELDS = [
  'session',
  'level',
  'state',
  'reason',
  'provider',
  'seq',
  'count',
  'dropped',
  'source',
  'view',
  'window',
  'latency_ms',
  'kind',
];

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function invalid(message, code = 'invalid_params') {
  return new ProtocolError(code, message, false);
}

function isPrimitive(value) {
  return value === null || ['string', 'number', 'boolean'].includes(typeof value);
}

export function createEventLog(options = {}) {
  const requested = options.max_entries;
  const maxEntries = Number.isInteger(requested) && requested > 0 ? requested : 500;
  const entries = [];

  function record(envelope) {
    if (!isObject(envelope) || typeof envelope.event !== 'string') {
      return;
    }
    const params = isObject(envelope.params) ? envelope.params : {};
    const entry = { code: envelope.event, ts_ms: Date.now() };
    for (const field of SAFE_EVENT_FIELDS) {
      const value = field === 'session'
        ? envelope[field] ?? params[field]
        : params[field];
      if (isPrimitive(value)) {
        entry[field] = value;
      }
    }
    entries.push(entry);
    if (entries.length > maxEntries) {
      entries.splice(0, entries.length - maxEntries);
    }
  }

  async function write(target) {
    const body = entries.map((entry) => JSON.stringify(entry)).join('\n');
    await mkdir(path.dirname(target), { recursive: true });
    await writeFile(target, body.length > 0 ? `${body}\n` : '');
    return entries.length;
  }

  return {
    record,
    write,
    get size() {
      return entries.length;
    },
  };
}

function bytesFrom(raw) {
  if (Buffer.isBuffer(raw)) {
    return raw;
  }
  if (raw instanceof Uint8Array || raw instanceof ArrayBuffer) {
    return Buffer.from(raw);
  }
  if (isObject(raw) && typeof raw.data === 'string' && raw.encoding === 'base64') {
    return Buffer.from(raw.data, 'base64');
  }
  throw invalid('The engine did not return audio bytes.', 'invalid_export');
}

function assertWav(bytes) {
  if (bytes.length < 44
    || bytes.subarray(0, 4).toString('latin1') !== 'RIFF'
    || bytes.subarray(8, 12).toString('latin1') !== 'WAVE') {
    throw invalid('The rendered audio is not a valid WAV file.', 'invalid_export');
  }
}

export function createExporter(options = {}) {
  const io = isObject(options.io) ? options.io : {};
  const exportConfig = isObject(io.export) ? io.export : {};
  const eventLog = options.eventLog || createEventLog(options);

  function enabled(kind) {
    return KINDS.includes(kind) && exportConfig[kind] === true;
  }

  function root() {
    const configured = typeof exportConfig.dir === 'string' && exportConfig.dir.length > 0
      ? exportConfig.dir
      : '.strdl/export';
    return path.resolve(configured);
  }

  function resolvePath(candidate, defaultName) {
    if (candidate !== undefined && (typeof candidate !== 'string' || candidate.length === 0)) {
      throw invalid('Export path must be a non-empty string.');
    }
    const target = path.resolve(candidate || path.join(root(), defaultName));
    const base = root();
    if (target !== base && !target.startsWith(`${base}${path.sep}`)) {
      throw invalid('Export path escaped runtime.io.export.dir.', 'path_outside_export_dir');
    }
    return target;
  }

  function requireEnabled(kind) {
    if (!KINDS.includes(kind)) {
      throw invalid(`Unknown export kind: ${kind}`);
    }
    if (!enabled(kind)) {
      throw invalid(`${kind} export is disabled by runtime.io.export.${kind}.`, 'io_disabled');
    }
  }

  async function wav(params, context = {}) {
    requireEnabled('wav');
    const target = resolvePath(params.path, 'pattern.wav');
    const engine = context.engine;
    if (!engine || typeof engine.renderPatternAudio !== 'function') {
      throw new ProtocolError('method_not_found', 'The engine does not implement renderPatternAudio.', false);
    }

    const raw = await engine.renderPatternAudio({
      session: params.session || context.session,
      audio: context.audio || {},
      cps: Number.isFinite(params.cps) && params.cps > 0 ? params.cps : undefined,
      begin: Number.isFinite(params.begin) ? params.begin : undefined,
      end: Number.isFinite(params.end) ? params.end : undefined,
      sample_rate: Number.isInteger(params.sample_rate) ? params.sample_rate : undefined,
    });
    const bytes = bytesFrom(raw);
    assertWav(bytes);
    await mkdir(path.dirname(target), { recursive: true });
    await writeFile(target, bytes);

    let audioReinitialized = false;
    if (typeof engine.initAudio === 'function') {
      try {
        await engine.initAudio(context.audio || {});
        audioReinitialized = true;
      } catch (error) {
        throw new ProtocolError(
          'audio_reinit_failed',
          `Audio could not be reinitialized after export: ${error.message}`,
          true,
        );
      }
    }

    return { path: target, bytes: bytes.length, audio_reinitialized: audioReinitialized };
  }

  async function png(params, context = {}) {
    requireEnabled('png');
    const source = typeof params.source === 'string' && params.source.length > 0 ? params.source : 'visual';
    const target = resolvePath(params.path, `${source}.png`);
    const visual = context.visual;
    if (!visual || typeof visual.snapshot !== 'function') {
      throw new ProtocolError('method_not_found', 'The visual controller does not implement snapshot.', false);
    }
    const result = await visual.snapshot({
      path: target,
      source: params.source,
      window: params.window,
    });
    if (!result || result.path !== target || !Number.isInteger(result.bytes)) {
      throw invalid('The visual controller did not produce a PNG snapshot.', 'invalid_export');
    }
    return { path: result.path, bytes: result.bytes };
  }

  async function events(params) {
    requireEnabled('events');
    const target = resolvePath(params.path, 'events.jsonl');
    const count = await eventLog.write(target);
    return { path: target, count };
  }

  return {
    wav,
    png,
    events,
    enabled,
    get eventLog() {
      return eventLog;
    },
  };
}
