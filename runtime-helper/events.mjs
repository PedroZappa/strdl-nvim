import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { event } from './protocol.mjs';
import { normalizeGeometry } from './geometry.mjs';

const LOG_BINDING = '__strdlEmitLog';
const GEOMETRY_BINDING = '__strdlEmitGeometry';
const IMAGE_BINDING = '__strdlEmitInlineImage';
const LEVELS = new Set(['debug', 'info', 'warn', 'error']);

// Bounds for the additive inline-image path. The page mirrors the dimension cap.
export const INLINE_IMAGE_LIMITS = Object.freeze({
  max_bytes: 1024 * 1024,
  max_dimension: 1024,
  max_widgets: 32,
  max_fps: 60,
});

export function emitLog(emit, session, level, message, data = null) {
  emit(event('log', { level, message, data, session }));
}

function logLevel(value) {
  if (LEVELS.has(value)) {
    return value;
  }
  const text = String(value ?? '').toLowerCase();
  if (text.includes('error')) {
    return 'error';
  }
  if (text.includes('warn')) {
    return 'warn';
  }
  return 'info';
}

function normalizeLogDetail(detail) {
  if (typeof detail === 'string') {
    return { level: 'info', message: detail, data: null };
  }
  if (!detail || typeof detail !== 'object') {
    return { level: 'info', message: String(detail ?? ''), data: null };
  }

  const level = logLevel(detail.level ?? detail.type);
  const rawMessage = detail.message ?? detail.text ?? detail;
  const message = typeof rawMessage === 'string' ? rawMessage : String(rawMessage);
  let data = detail.data ?? null;
  if (detail.type !== undefined) {
    data = data && typeof data === 'object' && !Array.isArray(data)
      ? { type: detail.type, ...data }
      : { type: detail.type };
  }
  return { level, message, data };
}

function installStrudelLogBridge() {
  const bindingName = '__strdlEmitLog';
  const handled = new WeakSet();
  const forward = (logEvent) => {
    if (!logEvent || handled.has(logEvent)) {
      return;
    }
    handled.add(logEvent);
    const bridge = window[bindingName];
    if (typeof bridge !== 'function') {
      return;
    }
    bridge(logEvent.detail !== undefined ? logEvent.detail : '');
  };

  window.addEventListener('strudel.log', forward);
  if (typeof document !== 'undefined') {
    document.addEventListener('strudel.log', forward);
  }
}

export async function attachPageEvents(page, emit, session = 'default', options = {}) {
  const detachments = [];
  const imageState = {
    last_at: new Map(),
    widgets: new Set(),
    now: typeof options.now === 'function' ? options.now : Date.now,
  };

  if (typeof page?.on === 'function') {
    const onConsole = (message) => {
      if (typeof message?.text !== 'function') {
        return;
      }
      const text = message.text();
      if (text.length === 0 || text.includes('data:image/')) {
        return;
      }
      emitLog(emit, session, 'info', text);
    };
    const onPageError = (error) => {
      emitLog(emit, session, 'error', error?.message ?? String(error));
    };

    page.on('console', onConsole);
    page.on('pageerror', onPageError);
    detachments.push(() => page.off?.('console', onConsole));
    detachments.push(() => page.off?.('pageerror', onPageError));
  }

  let bindingInstalled = false;
  if (typeof page?.exposeFunction === 'function') {
    await page.exposeFunction(LOG_BINDING, (detail) => {
      const normalized = normalizeLogDetail(detail);
      emitLog(emit, session, normalized.level, normalized.message, normalized.data);
    });
    await page.exposeFunction(IMAGE_BINDING, (detail) => {
      try {
        const match = /^data:image\/png;base64,(.+)$/.exec(String(detail?.data_url || ''));
        if (!match) {
          return;
        }
        const bytes = Buffer.from(match[1], 'base64');
        if (bytes.length === 0 || bytes.length > INLINE_IMAGE_LIMITS.max_bytes) {
          return;
        }
        const rawName = String(detail.widget_type || 'widget');
        if (rawName.length === 0 || rawName.length > 64) {
          return;
        }
        const name = rawName.replace(/[^a-zA-Z0-9_]/g, '_');
        if (!imageState.widgets.has(name)) {
          if (imageState.widgets.size >= INLINE_IMAGE_LIMITS.max_widgets) {
            return;
          }
          imageState.widgets.add(name);
        }
        const params = {
          path: '',
          widget_type: detail.widget_type,
          seq: detail.seq,
          session,
        };
        for (const key of ['width', 'height']) {
          const value = detail?.[key];
          if (value === undefined) {
            continue;
          }
          if (!Number.isInteger(value) || value < 1 || value > INLINE_IMAGE_LIMITS.max_dimension) {
            return;
          }
          params[key] = value;
        }
        if (detail?.source !== undefined) {
          if (detail.source !== 'canvas') {
            return;
          }
          params.source = detail.source;
        }
        const current = imageState.now();
        const previous = imageState.last_at.get(name);
        if (Number.isFinite(previous) && current - previous < 1000 / INLINE_IMAGE_LIMITS.max_fps) {
          return;
        }
        imageState.last_at.set(name, current);
        const file = path.join(os.tmpdir(), `strdl-inline-${process.pid}-${name}.png`);
        fs.writeFileSync(file, bytes);
        params.path = file;
        emit(event('visual_image', params));
      } catch {
        // Image output is additive; a failed local write never affects audio.
      }
    });
    await page.exposeFunction(GEOMETRY_BINDING, (detail) => {
      try {
        const params = normalizeGeometry(detail);
        emit(event('visual_geometry', { ...params, session }));
      } catch {
        // Malformed geometry is additive and ignored; never fail playback.
      }
    });
    bindingInstalled = true;
  }

  if (typeof page?.addInitScript === 'function') {
    await page.addInitScript(installStrudelLogBridge);
  }

  return async () => {
    imageState.last_at.clear();
    imageState.widgets.clear();
    for (const detach of detachments) {
      detach();
    }
    if (bindingInstalled && typeof page?.removeExposedFunction === 'function') {
      for (const binding of [LOG_BINDING, GEOMETRY_BINDING, IMAGE_BINDING]) {
        try {
          await page.removeExposedFunction(binding);
        } catch (error) {
          console.error(`strdl helper could not remove ${binding} binding: ${error.message}`);
        }
      }
    }
  };
}
