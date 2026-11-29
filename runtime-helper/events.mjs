import { event } from './protocol.mjs';

export function emitLog(emit, session, level, message, data = null) {
  emit(event('log', { level, message, data, session }));
}

export function attachPageEvents(page, emit, session = 'default') {
  const handlers = [];

  if (typeof page?.on !== 'function') {
    return () => {};
  }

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
  handlers.push(() => page.off?.('console', onConsole));
  handlers.push(() => page.off?.('pageerror', onPageError));

  return () => {
    for (const detach of handlers) {
      detach();
    }
  };
}
