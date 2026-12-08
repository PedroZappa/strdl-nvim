import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { event } from './protocol.mjs';
import { normalizeGeometry } from './geometry.mjs';

const LOG_BINDING = '__strdlEmitLog';
const GEOMETRY_BINDING = '__strdlEmitGeometry';
const IMAGE_BINDING = '__strdlEmitInlineImage';
const LEVELS = new Set(['debug', 'info', 'warn', 'error']);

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

export async function attachPageEvents(page, emit, session = 'default') {
  const detachments = [];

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
        const name = String(detail.widget_type || 'widget').replace(/[^a-zA-Z0-9_]/g, '_');
        const file = path.join(os.tmpdir(), `strdl-inline-${process.pid}-${name}.png`);
        fs.writeFileSync(file, Buffer.from(match[1], 'base64'));
        emit(event('visual_image', {
          path: file,
          widget_type: detail.widget_type,
          seq: detail.seq,
          session,
        }));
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
