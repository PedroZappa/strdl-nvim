/**
 * Advisory, local-only latency metrics for evaluations, frames and events.
 *
 * Counters and bounded duration samples are kept in memory and exposed through
 * createMetrics(). No data leaves the helper: snapshots are explicitly
 * non-telemetry and budgets only mark exceedances. Timing prefers
 * `performance.now()` and falls back to wall-clock `Date.now()`.
 *
 * @module strdl-helper/metrics
 */

/**
 * Integer counter table keyed by metric outcome.
 *
 * @typedef {Record<string, number>} Counter
 */

/**
 * Metrics collector returned by createMetrics().
 *
 * @typedef {object} MetricsCollector
 * @property {object} budgets - Effective advisory budgets.
 * @property {() => number} now - Monotonic timestamp source.
 * @property {Callable} recordEvalTrigger - Count an evaluation trigger.
 * @property {Callable} recordEval - Record an evaluation outcome.
 * @property {Callable} recordFrame - Record a frame outcome.
 * @property {Callable} recordEvent - Record an event action.
 * @property {Callable} recordControl - Record a control action.
 * @property {() => object} snapshot - Produce an advisory snapshot.
 * @property {Callable} reset - Reset counters and samples.
 */

/**
 * Schema tag included in every metrics snapshot.
 */
export const METRICS_VERSION = 'strdl/metrics/1';

/**
 * Maximum number of individual durations retained per sample buffer.
 */
const MAX_SAMPLES = 128;

/**
 * Test whether a value is a finite numeric primitive.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True only for finite numbers; NaN and Infinity are false.
 * @private
 */
function isFiniteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

/**
 * Create a fresh counter with shared timing fields and named outcome fields.
 *
 * @param {string[]} fields - Additional integer outcome keys to initialise.
 * @returns {Counter} Counter with count/total_ms/max_ms/budget_exceeded and each
 *   named field set to zero.
 * @private
 */
function newCounter(fields) {
  /** @type {Counter} */
  const counter = { count: 0, total_ms: 0, max_ms: 0, budget_exceeded: 0 };
  for (const field of fields) {
    counter[field] = 0;
  }
  return counter;
}

/**
 * Accumulate one finite duration into a counter and its sample buffer.
 *
 * Invalid or negative durations are ignored. The sample buffer is capped at
 * MAX_SAMPLES with oldest values discarded. A duration strictly above a finite
 * budget increments `budget_exceeded`.
 *
 * @param {Counter} counter - Counter to update.
 * @param {number[]} samples - Bounded duration sample buffer for this counter.
 * @param {number} duration - Milliseconds to record.
 * @param {number} [budget] - Optional advisory budget in milliseconds.
 * @returns {void} No value; both arguments are mutated.
 * @private
 */
function recordDuration(counter, samples, duration, budget) {
  if (!isFiniteNumber(duration) || duration < 0) {
    return;
  }
  counter.count += 1;
  counter.total_ms += duration;
  counter.max_ms = Math.max(counter.max_ms, duration);
  if (budget !== undefined && isFiniteNumber(budget) && duration > budget) {
    counter.budget_exceeded += 1;
  }
  samples.push(duration);
  while (samples.length > MAX_SAMPLES) {
    samples.shift();
  }
}

/**
 * Copy a counter and add a derived average duration.
 *
 * The average is zero when no durations were recorded. The original counter is
 * not modified.
 *
 * @param {Counter} counter - Counter to copy.
 * @returns {Counter} Snapshot with all fields plus `avg_ms`.
 * @private
 */
function copyCounter(counter) {
  /** @type {Counter} */
  const copy = { ...counter };
  copy.avg_ms = counter.count > 0 ? counter.total_ms / counter.count : 0;
  return copy;
}

/**
 * Return a monotonic-where-available high-resolution timestamp.
 *
 * Prefers `performance.now()` in both Node and page contexts and falls back to
 * `Date.now()` when the Performance API is absent.
 *
 * @returns {number} Current timestamp in milliseconds.
 */
export function now() {
  return typeof performance !== 'undefined' && typeof performance.now === 'function'
    ? performance.now()
    : Date.now();
}

/**
 * Create an isolated metrics collector.
 *
 * Budgets can be overridden; `trackMetrics: false` disables budget-exceedance
 * counting while still recording durations. Four counters (eval, frame, events,
 * controls) and three bounded sample buffers are maintained independently.
 *
 * @param {object} [options={}] - Collector options.
 * @param {number} [options.evalBudgetMs=16] - Advisory evaluation budget (ms).
 * @param {number} [options.frameBudgetMs=4] - Advisory frame budget (ms).
 * @param {boolean} [options.trackMetrics=true] - Set false to skip budget
 *   exceedance tracking.
 * @returns {MetricsCollector} Collector exposing recorders, `now()`,
 *   `snapshot()` and `reset()`.
 */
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

  /**
   * Increment the evaluation trigger counter.
   *
   * @returns {void} No value; the counter is mutated.
   * @private
   */
  function recordEvalTrigger() {
    counters.eval.triggered += 1;
  }

  /**
   * Record an evaluation outcome and its duration.
   *
   * Unknown outcomes fall back to `failed`. Duration samples are always kept
   * against the evaluation budget.
   *
   * @param {number} duration - Milliseconds spent evaluating.
   * @param {string} [outcome='completed'] - One of triggered/completed/failed/
   *   superseded/cancelled.
   * @returns {void} No value; counters are mutated.
   * @private
   */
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

  /**
   * Record a frame outcome, sampling duration only for queued frames.
   *
   * Unknown outcomes fall back to `invalid`; only `queued` frames contribute
   * duration samples against the frame budget.
   *
   * @param {string} outcome - One of received/queued/dropped/invalid/oversize.
   * @param {number} duration - Milliseconds associated with the frame.
   * @returns {void} No value; counters are mutated.
   * @private
   */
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

  /**
   * Record an event action, sampling duration for dispatched visual frames.
   *
   * Unknown actions fall back to `dropped`. Only `dispatched` events of type
   * `frame` or `visual_frame` contribute duration samples.
   *
   * @param {string} action - One of received/dispatched/dropped.
   * @param {string} eventType - Event name, used to detect frame events.
   * @param {number} duration - Milliseconds spent dispatching the event.
   * @returns {void} No value; counters are mutated.
   * @private
   */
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

  /**
   * Record a control request action and count priority transport methods.
   *
   * Any action other than `executed` counts as `queued`. Queued `stop`, `pause`
   * and `hush` methods additionally increment the priority counter.
   *
   * @param {string} action - `executed` or any value treated as queued.
   * @param {string} method - Requested method name.
   * @returns {void} No value; counters are mutated.
   * @private
   */
  function recordControl(action, method) {
    const key = action === 'executed' ? 'executed' : 'queued';
    counters.controls[key] += 1;
    if (key === 'queued' && (method === 'stop' || method === 'pause' || method === 'hush')) {
      counters.controls.priority += 1;
    }
  }

  /**
   * Produce an advisory, serialisable snapshot of all metrics.
   *
   * Reports METRICS_VERSION, explicit `telemetry: false`, current budgets,
   * per-counter copies with derived averages, and the retained sample counts.
   * No resource is mutated.
   *
   * @returns {object} Metrics snapshot safe to expose to callers.
   */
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

  /**
   * Reset all counters and sample buffers to their initial state.
   *
   * Budgets are not changed. Existing snapshot objects remain valid because
   * reset installs fresh counters and arrays rather than clearing in place.
   *
   * @returns {void} No value; collector state is replaced.
   */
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
