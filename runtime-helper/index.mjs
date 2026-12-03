import readline from 'node:readline';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import {
  VERSION,
  ProtocolError,
  assertVersion,
  decode,
  errorInfo,
  event,
  failure,
  isRequest,
  serialize,
  success,
} from './protocol.mjs';
import { createBrowser, resolveChromiumVersion } from './browser.mjs';
import { createEngine } from './engine.mjs';
import { attachPageEvents, emitLog } from './events.mjs';
import { createVisualController, visualCapabilities } from './visuals.mjs';
import { createMetrics } from './metrics.mjs';
import { createEventLog, createExporter } from './export.mjs';
import { createOscController } from './osc.mjs';
import { createMidiController } from './midi.mjs';

const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

const CAPABILITIES = Object.freeze({
  visual_sources: ['draw', 'hydra', 'native'],
  layouts: ['float', 'split', 'buffer', 'focus'],
  osc: false,
  midi: false,
  export: [],
});

const EXPORT_KINDS = ['wav', 'png', 'events'];
const AUDIO_KNOBS = Object.freeze({
  max_polyphony: 'maxPolyphony',
  multi_channel_orbits: 'multiChannelOrbits',
  audio_device_name: 'audioDeviceName',
  disable_worklets: 'disableWorklets',
});
const AUDIO_KNOB_MIN_WEB_VERSION = '1.3.0';

const DEFAULT_IO = Object.freeze({
  export: Object.freeze({
    dir: '.strdl/export',
    wav: false,
    png: false,
    events: false,
  }),
  osc: Object.freeze({ enable: false, host: '127.0.0.1', port: 8080 }),
  midi: Object.freeze({ enable: false }),
});

function booleanOr(value, fallback) {
  return typeof value === 'boolean' ? value : fallback;
}

function normalizeIo(candidate, base = DEFAULT_IO) {
  const source = isObject(candidate) ? candidate : {};
  const exportConfig = isObject(source.export) ? source.export : {};
  const oscConfig = isObject(source.osc) ? source.osc : {};
  const midiConfig = isObject(source.midi) ? source.midi : {};

  if (oscConfig.host !== undefined
    && (typeof oscConfig.host !== 'string' || oscConfig.host.length === 0)) {
    throw new ProtocolError('invalid_params', 'io.osc.host must be a non-empty string.', false);
  }
  if (oscConfig.port !== undefined
    && (!Number.isInteger(oscConfig.port) || oscConfig.port < 1 || oscConfig.port > 65535)) {
    throw new ProtocolError('invalid_params', 'io.osc.port must be an integer between 1 and 65535.', false);
  }

  return {
    export: {
      dir: typeof exportConfig.dir === 'string' && exportConfig.dir.length > 0
        ? exportConfig.dir
        : base.export.dir,
      wav: booleanOr(exportConfig.wav, base.export.wav),
      png: booleanOr(exportConfig.png, base.export.png),
      events: booleanOr(exportConfig.events, base.export.events),
    },
    osc: {
      enable: booleanOr(oscConfig.enable, base.osc.enable),
      host: typeof oscConfig.host === 'string' && oscConfig.host.length > 0
        ? oscConfig.host
        : base.osc.host,
      port: Number.isInteger(oscConfig.port) ? oscConfig.port : base.osc.port,
    },
    midi: {
      enable: booleanOr(midiConfig.enable, base.midi.enable),
    },
  };
}

async function packageVersion(relativePaths) {
  const paths = Array.isArray(relativePaths) ? relativePaths : [relativePaths];
  for (const relativePath of paths) {
    try {
      const file = path.join(HELPER_ROOT, relativePath);
      const data = JSON.parse(await readFile(file, 'utf8'));
      if (typeof data.version === 'string') {
        return data.version;
      }
    } catch {
      // Try the next metadata location.
    }
  }
  return 'unavailable';
}

function parseVersion(value) {
  const match = typeof value === 'string' ? /^(\d+)\.(\d+)\.(\d+)/.exec(value) : null;
  return match ? match.slice(1).map(Number) : null;
}

function versionAtLeast(value, minimum) {
  const actual = parseVersion(value);
  const required = parseVersion(minimum);
  if (!actual || !required) {
    return false;
  }
  for (let index = 0; index < required.length; index += 1) {
    if (actual[index] !== required[index]) {
      return actual[index] > required[index];
    }
  }
  return true;
}

export function createDispatcher(options = {}) {
  const session = options.session || 'default';
  const metrics = createMetrics();
  let io = normalizeIo(options.io);
  const eventLog = options.eventLog || createEventLog({ max_entries: options.event_log_max_entries });
  const rawEmit = options.emit || (() => {});
  const emit = (envelope) => {
    eventLog.record(envelope);
    const frameEvent = envelope && typeof envelope.event === 'string'
      && (envelope.event === 'visual_frame' || envelope.event === 'frame');
    const started = frameEvent ? metrics.now() : 0;
    try {
      rawEmit(envelope);
    } finally {
      if (frameEvent) {
        metrics.recordEvent('dispatched', envelope.event, metrics.now() - started);
      }
    }
  };

  let state = 'absent';
  let connectedState = 'disconnected';
  let helloDone = false;
  let consentGranted = false;
  let browser = null;
  let page = null;
  let engine = null;
  let detachPageEvents = null;
  let controlChain = Promise.resolve();
  let evaluating = null;
  let pendingEval = null;
  let visual = null;
  let exporter = null;
  let osc = null;
  let midi = null;
  let audioConfig = {};
  let audioGate = { applied: {}, ignored: [] };
  let reportedStrudelPackages = {};
  let cancelEpoch = 0;

  const log = (level, message, data = null) => emitLog(emit, session, level, message, data);

  function requireVisual() {
    if (visual) {
      return visual;
    }
    visual = createVisualController({
      emit,
      session,
      captureFrame: async (source, view, visualOptions) => {
        const activeEngine = requireEngine();
        if (typeof activeEngine.captureFrame !== 'function') {
          throw new ProtocolError('method_not_found', 'Engine does not implement captureFrame.', false);
        }
        return activeEngine.captureFrame(source, view, visualOptions);
      },
      patternSource: async (source, view, visualOptions) => {
        const activeEngine = requireEngine();
        if (typeof activeEngine.patternEvents !== 'function') {
          throw new ProtocolError('method_not_found', 'Engine does not implement patternEvents.', false);
        }
        return activeEngine.patternEvents(source, view, visualOptions);
      },
      onWarning: (data) => {
        metrics.recordFrame(data.code === 'frame_oversize' ? 'oversize' : 'invalid', 0);
        log('warn', data.message, { code: data.code });
      },
    });
    return visual;
  }

  function requireExporter() {
    if (!exporter) {
      exporter = createExporter({ io, eventLog });
    }
    return exporter;
  }

  function requireOsc() {
    if (!osc) {
      osc = createOscController({ io, oscPeer: options.oscPeer, oscPeerFactory: options.oscPeerFactory });
    }
    return osc;
  }

  function requireMidi() {
    if (!midi) {
      midi = createMidiController({ io, midiPeer: options.midiPeer, engine });
    }
    return midi;
  }

  function applyIo(params = {}) {
    if (!isObject(params.io)) {
      return;
    }
    const next = normalizeIo(params.io, io);
    if (osc) {
      osc.close();
      osc = null;
    }
    if (midi) {
      midi.close();
      midi = null;
    }
    exporter = null;
    io = next;
  }

  function normalizeAudio(params = {}) {
    const requested = isObject(params.engine) ? params.engine : {};
    const supported = versionAtLeast(
      reportedStrudelPackages['@strudel/web'],
      AUDIO_KNOB_MIN_WEB_VERSION,
    );
    const applied = {};
    const ignored = [];

    for (const [luaName, camelName] of Object.entries(AUDIO_KNOBS)) {
      const value = requested[luaName];
      if (value === undefined) {
        continue;
      }
      if (!supported) {
        ignored.push(luaName);
        continue;
      }
      if (camelName === 'maxPolyphony'
        && (!Number.isInteger(value) || value < 1)) {
        throw new ProtocolError('invalid_params', 'engine.max_polyphony must be a positive integer.', false);
      }
      if ((camelName === 'multiChannelOrbits' || camelName === 'disableWorklets')
        && typeof value !== 'boolean') {
        throw new ProtocolError('invalid_params', `engine.${luaName} must be a boolean.`, false);
      }
      if (camelName === 'audioDeviceName'
        && value !== false
        && (typeof value !== 'string' || value.length === 0)) {
        throw new ProtocolError('invalid_params', 'engine.audio_device_name must be false or a non-empty string.', false);
      }
      applied[camelName] = value;
    }

    return { applied, ignored };
  }

  function recordAudioConfig(params = {}, replace = false) {
    const normalized = normalizeAudio(params);
    audioConfig = replace ? normalized.applied : { ...audioConfig, ...normalized.applied };
    audioGate = { applied: { ...normalized.applied }, ignored: [...normalized.ignored] };
    if (normalized.ignored.length > 0) {
      log('warn', 'audio knobs ignored for an unsupported Strudel version', {
        code: 'audio_knobs_ignored',
        strudel_web_version: reportedStrudelPackages['@strudel/web'] || 'unavailable',
        knobs: normalized.ignored,
      });
    }
    return audioGate;
  }

  async function resolveStrudelPackages() {
    if (isObject(options.strudelPackages)) {
      return { ...options.strudelPackages };
    }
    return {
      '@strudel/web': await packageVersion([
        'public/vendor/@strudel/web/package.json',
        'node_modules/@strudel/web/package.json',
      ]),
      '@strudel/repl': await packageVersion([
        'public/vendor/@strudel/repl/package.json',
        'node_modules/@strudel/repl/package.json',
      ]),
      '@strudel/draw': await packageVersion([
        'public/vendor/@strudel/draw/package.json',
        'node_modules/@strudel/draw/package.json',
      ]),
    };
  }

  function ioCapabilities() {
    const exportConfig = isObject(io.export) ? io.export : {};
    const oscConfig = isObject(io.osc) ? io.osc : {};
    const midiConfig = isObject(io.midi) ? io.midi : {};
    return {
      export: EXPORT_KINDS.filter((kind) => exportConfig[kind] === true),
      osc: oscConfig.enable === true,
      midi: midiConfig.enable === true,
    };
  }

  function emitStatus(nextState, extra = {}) {
    state = nextState;
    emit(event('status', { state, provider: 'headless', session, ...extra }));
  }

  function engineOptions(params = {}) {
    const requested = params.engine && typeof params.engine === 'object' ? params.engine : {};
    return { ...options, ...requested, audio: { ...audioConfig } };
  }

  async function helloResult(params = {}) {
    applyIo(params);
    reportedStrudelPackages = await resolveStrudelPackages();
    recordAudioConfig(params, true);
    const resolved = engineOptions(params);
    const resolver = resolved.chromiumVersionResolver || options.chromiumVersionResolver;
    let chromiumVersion = 'unknown';
    if (browser && typeof browser.version === 'function') {
      chromiumVersion = await browser.version();
    } else if (typeof resolver === 'function') {
      chromiumVersion = await resolver(resolved);
    } else {
      chromiumVersion = await resolveChromiumVersion(resolved);
    }

    return {
      helper_version: await packageVersion('package.json'),
      protocol_version: VERSION,
      strudel_packages: { ...reportedStrudelPackages },
      chromium_version: chromiumVersion,
      capabilities: { ...CAPABILITIES, visual: visualCapabilities(), ...ioCapabilities() },
      audio: { ...audioGate },
    };
  }

  async function attachPage(page) {
    detachPageEvents = await attachPageEvents(page, emit, session);
  }

  async function ensureEngine(params = {}) {
    if (engine) {
      return engine;
    }

    const resolved = engineOptions(params);
    if (options.engineFactory) {
      engine = await options.engineFactory(resolved, { session });
      await applyAudioConfig();
      return engine;
    }

    browser = await (options.browserFactory
      ? options.browserFactory({ ...resolved, onPage: attachPage })
      : createBrowser({ ...resolved, onPage: attachPage }));
    page = browser.page;
    if (!detachPageEvents) {
      await attachPage(page);
    }
    engine = createEngine(page, { session });
    return engine;
  }

  function requireHello() {
    if (!helloDone) {
      throw new ProtocolError('hello_required', 'The first request must be hello.', false);
    }
  }

  function requireEngine() {
    if (!engine) {
      throw new ProtocolError('engine_not_connected', 'Connect to the hidden engine first.', true);
    }
    return engine;
  }

  async function applyAudioConfig() {
    if (engine && Object.keys(audioConfig).length > 0 && typeof engine.configureAudio === 'function') {
      await engine.configureAudio({ ...audioConfig });
    }
  }

  function bumpCancelEpoch() {
    cancelEpoch += 1;
    cancelPendingEvaluate();
  }

  function skippedEvaluateResult() {
    return {
      ok: true,
      eval_error: null,
      latency_ms: 0,
      skipped: true,
      reason: 'control_cancelled',
    };
  }

  async function handle(request) {
    const method = request.method;
    const params = isRequest(request) && request.params && typeof request.params === 'object'
      ? request.params
      : {};

    if (method === 'hello') {
      const result = await helloResult(params);
      helloDone = true;
      connectedState = 'ready';
      emitStatus('ready', { handshake: true });
      return result;
    }

    requireHello();

    if (method === 'consent') {
      consentGranted = params.autoplay === true;
      if (consentGranted && engine && typeof engine.initAudio === 'function') {
        try {
          await engine.initAudio();
        } catch (error) {
          log('warn', 'audio_init_failed', { message: error?.message ?? String(error) });
        }
      }
      emitStatus(state, { consent: consentGranted ? 'granted' : 'not granted' });
      return { granted: consentGranted, scope: 'session' };
    }

    if (method === 'connect') {
      applyIo(params);
      recordAudioConfig(params);
      const activeEngine = await ensureEngine(params);
      await applyAudioConfig();
      if (typeof activeEngine.attach === 'function') {
        await activeEngine.attach();
      }
      if (visual) {
        visual.resume();
      }
      connectedState = 'ready';
      emitStatus('ready');
      return { state: 'ready', provider: 'headless', engine: 'hidden' };
    }

    if (method === 'disconnect') {
      bumpCancelEpoch();
      if (visual) {
        visual.pause();
      }
      if (engine && typeof engine.detach === 'function') {
        engine.detach();
      }
      connectedState = 'disconnected';
      emitStatus('disconnected');
      return { state: 'disconnected' };
    }

    if (method === 'evaluate') {
      throw new ProtocolError('internal_error', 'evaluate is handled by the coalescing path.', false);
    }

    if (method === 'status') {
      return {
        state,
        provider: 'headless',
        session,
        engine: engine ? 'hidden' : 'absent',
        consent: consentGranted ? 'granted' : 'not granted',
        visual: {
          streams: visual ? visual.status().streams : [],
          applied: visual ? visual.getConfig() : visualCapabilities().applied,
        },
        audio: { ...audioConfig },
        io: { ...ioCapabilities() },
      };
    }

    if (method === 'logs') {
      const entries = await requireEngine().logs();
      return { entries: Array.isArray(entries) ? entries : [] };
    }

    if (method === 'stop' || method === 'pause' || method === 'hush') {
      bumpCancelEpoch();
      await requireEngine()[method]();
      return {};
    }

    if (method === 'tempo') {
      if (!Number.isFinite(params.bpm) || params.bpm <= 0) {
        throw new ProtocolError('invalid_params', 'tempo requires a positive bpm.', false);
      }
      await requireEngine().tempo(params.bpm);
      return {};
    }

    if (method === 'mute') {
      if (typeof params.state !== 'boolean') {
        throw new ProtocolError('invalid_params', 'mute requires a boolean state.', false);
      }
      await requireEngine().mute(params.state);
      return {};
    }

    if (method === 'quit') {
      bumpCancelEpoch();
      await closeInternal();
      return { state: 'absent' };
    }

    if (method === 'configure_visual') {
      return requireVisual().configure(params);
    }

    if (method === 'start_visual') {
      return requireVisual().start(params);
    }

    if (method === 'stop_visual') {
      return requireVisual().stop(params);
    }

    if (method === 'visual.visibility' || method === 'visual_visibility') {
      return requireVisual().visibility(params);
    }

    if (method === 'visual_status') {
      return requireVisual().status();
    }

    if (method === 'visual.snapshot') {
      return requireVisual().snapshot(params);
    }

    if (method === 'export.wav') {
      return requireExporter().wav(params, {
        engine,
        session,
        audio: audioConfig,
      });
    }

    if (method === 'export.png') {
      return requireExporter().png(params, { visual: requireVisual() });
    }

    if (method === 'export.events') {
      return requireExporter().events(params);
    }

    if (method === 'osc.configure') {
      return requireOsc().configure(params);
    }

    if (method === 'midi.configure') {
      return requireMidi().configure(params);
    }

    throw new ProtocolError('method_not_found', `Unknown method: ${method}`, false);
  }

  async function handleEvaluate(request) {
    requireHello();
    const params = request.params && typeof request.params === 'object' ? request.params : {};
    const meta = params.meta && typeof params.meta === 'object' ? params.meta : {};

    if (typeof params.code !== 'string') {
      throw new ProtocolError('invalid_params', 'evaluate requires string code.', false);
    }
    if (!Number.isInteger(meta.bufnr)) {
      throw new ProtocolError('invalid_params', 'evaluate requires an explicit meta.bufnr.', false);
    }
    if (meta.autostart === true && !consentGranted) {
      throw new ProtocolError(
        'autoplay_consent_required',
        'Explicit autoplay consent is required before a user gesture.',
        true,
      );
    }

    const activeEngine = requireEngine();
    const epoch = cancelEpoch;
    metrics.recordEvalTrigger();
    await new Promise((resolve) => setImmediate(resolve));
    if (epoch !== cancelEpoch) {
      metrics.recordEval(0, 'cancelled');
      return skippedEvaluateResult();
    }

    const startedAt = metrics.now();
    emitStatus('evaluating');
    try {
      const result = await activeEngine.evaluate(params.code, meta);
      const duration = metrics.now() - startedAt;
      if (epoch !== cancelEpoch) {
        metrics.recordEval(duration, 'cancelled');
        emitStatus(connectedState);
        return skippedEvaluateResult();
      }
      metrics.recordEval(duration, 'completed');
      emitStatus(connectedState);
      return {
        ok: true,
        eval_error: null,
        latency_ms: Number.isFinite(result?.latency_ms) ? result.latency_ms : 0,
        skipped: false,
      };
    } catch (error) {
      const duration = metrics.now() - startedAt;
      if (epoch !== cancelEpoch) {
        metrics.recordEval(duration, 'cancelled');
        emitStatus(connectedState);
        return skippedEvaluateResult();
      }
      metrics.recordEval(duration, 'failed');
      emitStatus(connectedState);
      const preflightCodes = new Set([
        'hello_required',
        'invalid_params',
        'autoplay_consent_required',
        'engine_not_connected',
      ]);
      const preflight = error instanceof ProtocolError && preflightCodes.has(error.code);
      if (error instanceof ProtocolError && error.code === 'eval_error') {
        emit(event('eval_error', { message: error.message, code: error.code, session }));
        throw error;
      }
      if (!preflight) {
        const message = error?.message ?? String(error);
        emit(event('eval_error', { message, code: 'eval_error', session }));
        throw new ProtocolError('eval_error', message, false);
      }
      throw error;
    }
  }

  function emitResponse(id, result) {
    emit(success(id, result));
    return success(id, result);
  }

  function cancelPendingEvaluate() {
    if (!pendingEval) {
      return;
    }
    const entry = pendingEval;
    pendingEval = null;
    const response = emitResponse(entry.request.id, skippedEvaluateResult());
    entry.resolve(response);
    metrics.recordEvalTrigger();
    metrics.recordEval(0, 'cancelled');
  }

  function makeFailure(id, error) {
    const info = errorInfo(error);
    return failure(id, info.code, info.message, info.retryable);
  }

  function emitFailure(id, error) {
    const response = makeFailure(id, error);
    emit(response);
    return response;
  }

  async function run(request) {
    try {
      const result = await handle(request);
      metrics.recordControl('executed', request.method);
      return emitResponse(request.id, result);
    } catch (error) {
      metrics.recordControl('executed', request.method);
      return emitFailure(request.id, error);
    }
  }

  async function executeEvaluate(request) {
    try {
      return success(request.id, await handleEvaluate(request));
    } catch (error) {
      return makeFailure(request.id, error);
    }
  }

  function supersedeEvaluate(entry) {
    if (!entry || entry.stale) {
      return;
    }
    entry.stale = true;
    metrics.recordEval(0, 'superseded');
    const response = emitFailure(
      entry.request.id,
      new ProtocolError('eval_superseded', 'A newer evaluation superseded this request.', true),
    );
    entry.resolve(response);
  }

  function startEvaluate(request) {
    let resolveRequest;
    const promise = new Promise((resolve) => {
      resolveRequest = resolve;
    });
    const entry = { request, resolve: resolveRequest, stale: false };
    evaluating = entry;

    executeEvaluate(request).then((response) => {
      if (!entry.stale) {
        emit(response);
        entry.resolve(response);
      }
      if (evaluating === entry) {
        evaluating = null;
      }
      if (pendingEval) {
        const next = pendingEval;
        pendingEval = null;
        coalesceEvaluate(next.request).then(next.resolve);
      }
    });
    return promise;
  }

  function coalesceEvaluate(request) {
    if (!evaluating) {
      return startEvaluate(request);
    }

    supersedeEvaluate(pendingEval);
    pendingEval = null;
    supersedeEvaluate(evaluating);
    return new Promise((resolve) => {
      pendingEval = { request, resolve };
    });
  }

  function dispatch(message) {
    let request;
    try {
      request = assertVersion(message);
    } catch (error) {
      return Promise.resolve(emitFailure(message?.id ?? 0, error));
    }

    metrics.recordEvent('received', request.method);
    if (request.method === 'evaluate') {
      return coalesceEvaluate(request);
    }

    metrics.recordControl('queued', request.method);
    const next = () => run(request);
    controlChain = controlChain.then(next, next);
    return controlChain;
  }

  async function closeInternal() {
    if (visual) {
      await visual.close();
      visual = null;
    }
    if (osc) {
      osc.close();
      osc = null;
    }
    if (midi) {
      midi.close();
      midi = null;
    }
    if (detachPageEvents) {
      await detachPageEvents();
      detachPageEvents = null;
    }
    if (engine && typeof engine.close === 'function') {
      await engine.close();
    }
    if (browser && typeof browser.close === 'function') {
      await browser.close();
    }
    engine = null;
    page = null;
    browser = null;
    helloDone = false;
    consentGranted = false;
    state = 'absent';
    connectedState = 'disconnected';
  }

  return {
    dispatch,
    async close() {
      await closeInternal();
    },
    get state() {
      return state;
    },
    get consent() {
      return consentGranted ? 'granted' : 'not granted';
    },
    get metrics() {
      return metrics.snapshot();
    },
  };
}

export async function handleLine(line, dispatcher, emit = () => {}) {
  let message;
  try {
    message = decode(line);
  } catch (error) {
    emitLog(emit, 'default', 'warn', error.message, { code: error.code });
    return;
  }

  if (!isRequest(message)) {
    emitLog(emit, 'default', 'warn', 'ignored non-request envelope');
    return;
  }

  await dispatcher.dispatch(message);
}

export function startStdio(options = {}) {
  const emit = options.emit || ((envelope) => {
    process.stdout.write(serialize(envelope));
  });
  const dispatcher = createDispatcher({ ...options, emit });
  const input = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });

  input.on('line', (line) => {
    handleLine(line, dispatcher, emit).catch((error) => {
      emitLog(emit, 'default', 'error', error?.message ?? String(error));
    });
  });

  input.on('close', () => {
    dispatcher.close().finally(() => process.exit(0));
  });

  return dispatcher;
}

const entry = process.argv[1] ? pathToFileURL(process.argv[1]).href : '';
if (entry === import.meta.url) {
  startStdio();
}
