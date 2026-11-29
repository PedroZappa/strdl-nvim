export const METRICS_VERSION = 'strdl/metrics/1';

const MAX_SAMPLES = 128;

function isFiniteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

function newCounter(fields) {
  const counter = { count: 0, total_ms: 0, max_ms: 0, budget_exceeded: 0 };
  for (const field of fields) {
    counter[field] = 0;
  }
  return counter;
}

function recordDuration(counter, samples, duration, budget) {
  if (!isFiniteNumber(duration) || duration < 0) {
    return;
  }
  counter.count += 1;
  counter.total_ms += duration;
  counter.max_ms = Math.max(counter.max_ms, duration);
  if (isFiniteNumber(budget) && duration > budget) {
    counter.budget_exceeded += 1;
  }
  samples.push(duration);
  while (samples.length > MAX_SAMPLES) {
    samples.shift();
  }
}

function copyCounter(counter) {
  const copy = { ...counter };
  copy.avg_ms = counter.count > 0 ? counter.total_ms / counter.count : 0;
  return copy;
}

export function now() {
  return typeof performance !== 'undefined' && typeof performance.now === 'function'
    ? performance.now()
    : Date.now();
}

export function createMetrics(options = {}) {
  const budgets = {
    eval_ms: isFiniteNumber(options.evalBudgetMs) ? options.evalBudgetMs : 16,
    frame_ms: isFiniteNumber(options.frameBudgetMs) ? options.frameBudgetMs : 4,
    track_metrics: options.trackMetrics !== false,
  };

  const counters = {
    eval: newCounter(['triggered', 'completed', 'failed', 'superseded', 'cancelled']),
    frame: newCounter(['received', 'queued', 'dropped', 'invalid', 'oversize']),
    events: newCounter(['received', 'dispatched', 'dropped']),
    controls: newCounter(['queued', 'executed', 'priority']),
  };
  const samples = { eval: [], frame: [], events: [] };

  function recordEvalTrigger() {
    counters.eval.triggered += 1;
  }

  function recordEval(duration, outcome = 'completed') {
    const key = Object.hasOwn(counters.eval, outcome) ? outcome : 'failed';
    counters.eval[key] += 1;
    recordDuration(
      counters.eval,
      samples.eval,
      duration,
      budgets.track_metrics ? budgets.eval_ms : undefined,
    );
  }

  function recordFrame(outcome, duration) {
    const key = Object.hasOwn(counters.frame, outcome) ? outcome : 'invalid';
    counters.frame[key] += 1;
    if (key === 'queued') {
      recordDuration(
        counters.frame,
        samples.frame,
        duration,
        budgets.track_metrics ? budgets.frame_ms : undefined,
      );
    }
  }

  function recordEvent(action, eventType, duration) {
    const key = Object.hasOwn(counters.events, action) ? action : 'dropped';
    counters.events[key] += 1;
    if (key === 'dispatched' && (eventType === 'frame' || eventType === 'visual_frame')) {
      recordDuration(
        counters.events,
        samples.events,
        duration,
        budgets.track_metrics ? budgets.frame_ms : undefined,
      );
    }
  }

  function recordControl(action, method) {
    const key = action === 'executed' ? 'executed' : 'queued';
    counters.controls[key] += 1;
    if (key === 'queued' && (method === 'stop' || method === 'pause' || method === 'hush')) {
      counters.controls.priority += 1;
    }
  }

  function snapshot() {
    return {
      schema: METRICS_VERSION,
      advisory: true,
      telemetry: false,
      budgets: { ...budgets },
      counters: {
        eval: copyCounter(counters.eval),
        frame: copyCounter(counters.frame),
        events: copyCounter(counters.events),
        controls: copyCounter(counters.controls),
      },
      samples: {
        eval: samples.eval.length,
        frame: samples.frame.length,
        events: samples.events.length,
      },
    };
  }

  function reset() {
    counters.eval = newCounter(['triggered', 'completed', 'failed', 'superseded', 'cancelled']);
    counters.frame = newCounter(['received', 'queued', 'dropped', 'invalid', 'oversize']);
    counters.events = newCounter(['received', 'dispatched', 'dropped']);
    counters.controls = newCounter(['queued', 'executed', 'priority']);
    samples.eval = [];
    samples.frame = [];
    samples.events = [];
  }

  return {
    budgets,
    now,
    recordEvalTrigger,
    recordEval,
    recordFrame,
    recordEvent,
    recordControl,
    snapshot,
    reset,
  };
}
