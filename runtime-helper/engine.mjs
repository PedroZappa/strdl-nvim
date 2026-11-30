import { ProtocolError } from './protocol.mjs';
import { normalizeCaptureResult, normalizePatternPayload } from './visuals.mjs';

export function createEngine(page, options = {}) {
  const session = options.session || 'default';
  let detached = false;

  function requireConnected() {
    if (detached) {
      throw new ProtocolError('engine_not_connected', 'The engine transport is detached.', true);
    }
  }

  async function callMirror(method, args = []) {
    requireConnected();
    return page.evaluate(async ({ methodName, methodArgs }) => {
      const mirror = window.strudelMirror;
      if (!mirror || typeof mirror[methodName] !== 'function') {
        throw new Error(`strudelMirror.${methodName} is unavailable`);
      }
      return mirror[methodName](...methodArgs);
    }, { methodName: method, methodArgs: args });
  }

  return {
    async evaluate(code, meta) {
      requireConnected();
      const started = Date.now();
      const result = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.evaluate !== 'function') {
          return { ok: false, eval_error: 'strudelMirror.evaluate is unavailable' };
        }
        const startedAt = performance.now();
        const output = await mirror.evaluate({
          code: payload.code,
          meta: payload.meta,
        });
        return {
          ok: output?.ok !== false,
          eval_error: output?.eval_error ?? mirror.repl?.state?.evalError ?? null,
          latency_ms: Math.round(performance.now() - startedAt),
        };
      }, { code, meta });

      if (!result?.ok || result.eval_error) {
        throw new ProtocolError('eval_error', String(result?.eval_error ?? 'evaluation failed'), false);
      }
      return {
        ok: true,
        eval_error: null,
        latency_ms: Number.isFinite(result.latency_ms) ? result.latency_ms : Date.now() - started,
      };
    },

    async stop() {
      await callMirror('stop');
      return {};
    },

    async pause() {
      await callMirror('pause');
      return {};
    },

    async hush() {
      await callMirror('hush');
      return {};
    },

    async tempo(bpm) {
      await callMirror('tempo', [bpm]);
      return {};
    },

    async mute(state) {
      await callMirror('mute', [state]);
      return {};
    },

    async logs() {
      return callMirror('logs');
    },

    async renderPatternAudio(options = {}) {
      requireConnected();
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.renderPatternAudio !== 'function') {
          throw new Error('strudelMirror.renderPatternAudio is unavailable');
        }
        return mirror.renderPatternAudio(payload);
      }, options);
      if (!raw) {
        throw new ProtocolError('invalid_export', 'The hidden engine returned no audio data.', false);
      }
      if (typeof raw === 'string') {
        return Buffer.from(raw, 'base64');
      }
      if (raw.encoding === 'base64' && typeof raw.data === 'string') {
        return Buffer.from(raw.data, 'base64');
      }
      throw new ProtocolError('invalid_export', 'The hidden engine returned unsupported audio data.', false);
    },

    async initAudio(options = {}) {
      await callMirror('initAudio', [options]);
      return {};
    },

    async configureAudio(options = {}) {
      await callMirror('configureAudio', [options]);
      return {};
    },

    async configureMidi(options = {}) {
      return callMirror('configureMidi', [options]);
    },

    async captureFrame(source, view, options = {}) {
      requireConnected();
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.captureFrame !== 'function') {
          throw new Error('strudelMirror.captureFrame is unavailable');
        }
        return mirror.captureFrame(payload);
      }, {
        source,
        view,
        max_width: options.max_width ?? null,
        max_height: options.max_height ?? null,
      });
      return normalizeCaptureResult(raw);
    },

    async patternEvents(source, view, options = {}) {
      requireConnected();
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.patternEvents !== 'function') {
          throw new Error('strudelMirror.patternEvents is unavailable');
        }
        return mirror.patternEvents(payload);
      }, { source, view, max_events: options.max_events ?? null });
      if (raw === null || raw === undefined) {
        return null;
      }
      return normalizePatternPayload(raw);
    },

    async status() {
      return callMirror('status');
    },

    attach() {
      detached = false;
      return {};
    },

    detach() {
      detached = true;
    },

    async close() {
      detached = true;
      return {};
    },

    session,
  };
}
