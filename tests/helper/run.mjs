/**
 * Authoritative helper test entry point invoked by `tests/run.sh`.
 *
 * Eagerly imports every helper spec module from this directory; each module
 * default-exports an array of `{ name, fn }` cases discovered through the
 * `suites` registry below. Layer selection is driven by the comma-separated
 * `STRDL_HELPER_TESTS` environment variable: when set, only those named suites
 * run, otherwise all registered suites run, and an unknown name fails loudly
 * before any case executes. `tests/run.sh` sets this variable for the
 * `observability` (`metrics`) and `io` layers and calls this file with `node`.
 *
 * Specs and the `harness.mjs` runner own the local environment and fakes: cases
 * use plain objects, fake peers/contexts and, where needed, local Node child
 * processes. No real browser, visible window, LSP server, Telescope picker,
 * network access or telemetry is involved. Results are printed as PASS/FAIL
 * lines plus a `STRDL_TEST_RESULT` summary that `tests/run.sh` parses.
 *
 * @module tests.helper.run
 */
import { run } from './harness.mjs';
import analyserSilenceTests from './analyser-silence.test.mjs';
import animateOptionsTests from './animate-options.test.mjs';
import protocolTests from './protocol.test.mjs';
import engineTests from './engine.test.mjs';
import logicalSourceTests from './logical-source.test.mjs';
import patternCombinerTests from './pattern-combiner.test.mjs';
import pianorollWindowTests from './pianoroll-window.test.mjs';
import pitchwheelOptionsTests from './pitchwheel-options.test.mjs';
import pitchwheelParityTests from './pitchwheel-parity.test.mjs';
import pianorollParityTests from './pianoroll-parity.test.mjs';
import punchcardOptionsTests from './punchcard-options.test.mjs';
import punchcardParityTests from './punchcard-parity.test.mjs';
import scopeFrameTests from './scope-frame.test.mjs';
import scopeParityTests from './scope-parity.test.mjs';
import spectrumFrameTests from './spectrum-frame.test.mjs';
import spectrumWaterfallTests from './spectrum-waterfall.test.mjs';
import printSinkTests from './print-sink.test.mjs';
import websocketBridgeTests from './websocket-bridge.test.mjs';
import spectrumParityTests from './spectrum-parity.test.mjs';
import spectrumWaterfallWizardTests from './spectrum-waterfall-wizard.test.mjs';
import spiralOptionsTests from './spiral-options.test.mjs';
import spiralParityTests from './spiral-parity.test.mjs';
import sourceOffsetMapTests from './source-offset-map.test.mjs';
import miniLocationTests from './mini-location.test.mjs';
import eventsTests from './events.test.mjs';
import visualTests from './visual.test.mjs';
import visualImageTests from './visual-image.test.mjs';
import pngPixelsTests from './png-pixels.test.mjs';
import transportTests from './transport.test.mjs';
import metricsTests from './metrics.test.mjs';
import ioTests from './io.test.mjs';
import referenceTests from './reference.test.mjs';
import visualMatrixTests from './visual-matrix.test.mjs';
import sidebarManualTests from './sidebar-manual.test.mjs';
import externalIoManualTests from './external-io-manual.test.mjs';
import hydraVisualManualTests from './hydra-visual-manual.test.mjs';
import mcpManualTests from './mcp-manual.test.mjs';
import mcpContextManualTests from './mcp-context-manual.test.mjs';
import mcpRuntimeTests from './mcp-runtime.test.mjs';
import mcpRuntimeManualTests from './mcp-runtime-manual.test.mjs';
import labelEvalManualTests from './label-eval-manual.test.mjs';
import completionWizardTests from './completion-wizard.test.mjs';
import completionDocWizardTests from './completion-doc-wizard.test.mjs';
import errorVisibilityTests from './error_visibility.test.mjs';
import fullWindowWizardTests from './full-window-wizard.test.mjs';
import extmarksWizardTests from './extmarks-wizard.test.mjs';
import scaffoldWizardTests from './scaffold-wizard.test.mjs';
import scaffoldStyleWizardTests from './scaffold-style-wizard.test.mjs';
import wizardResumeTests from './wizard-resume.test.mjs';
import samplesWizardTests from './samples-wizard.test.mjs';
import effectsWizardTests from './effects-wizard.test.mjs';
import mixerWizardTests from './mixer-wizard.test.mjs';
import mixerVariantWizardTests from './mixer-variant-wizard.test.mjs';
import mixerPerfWizardTests from './mixer-perf-wizard.test.mjs';
import sourceHighlightWizardTests from './source-highlight-wizard.test.mjs';
import pianorollOrderTests from './pianoroll-order.test.mjs';
import multiCallWizardTests from './multi-call-wizard.test.mjs';
import wizardColorsTests from './wizard-colors.test.mjs';
import terminalColorsTests from './terminal-colors.test.mjs';
import visualSessionAudioTests from './visual-session-audio.test.mjs';
import sessionHistoryTests from './session-history.test.mjs';
import chordAudioParityTests from './chord-audio-parity.test.mjs';
import activeOnsetTests from './active-onset.test.mjs';
import docCommentsTests from './doc-comments.test.mjs';
import menuTests from './menu.test.mjs';
import tmpPngTests from './tmp-png.test.mjs';
import fullWindowOptionsTests from './full-window-options.test.mjs';
import depsTests from './deps.test.mjs';
import stdioBoundsTests from './stdio-bounds.test.mjs';
import sliderOptionsTests from './slider-options.test.mjs';
import sliderWizardTests from './slider-wizard.test.mjs';
import browserPolicyTests from './browser-policy.test.mjs';
import browserPolicyWizardTests from './browser-policy-wizard.test.mjs';

/** Registry of discovered spec modules keyed by suite name. */
/** @type {Record<string, Array<{name: string, fn: Callable}>>} */
const suites = {
  'analyser-silence': analyserSilenceTests,
  'animate-options': animateOptionsTests,
  protocol: protocolTests,
  engine: engineTests,
  'logical-source': logicalSourceTests,
  'pattern-combiner': patternCombinerTests,
  'pianoroll-window': pianorollWindowTests,
  'pitchwheel-options': pitchwheelOptionsTests,
  'pitchwheel-parity': pitchwheelParityTests,
  'pianoroll-parity': pianorollParityTests,
  'punchcard-options': punchcardOptionsTests,
  'punchcard-parity': punchcardParityTests,
  'scope-frame': scopeFrameTests,
  'scope-parity': scopeParityTests,
  'spectrum-frame': spectrumFrameTests,
  'spectrum-waterfall': spectrumWaterfallTests,
  'print-sink': printSinkTests,
  'websocket-bridge': websocketBridgeTests,
  'spectrum-parity': spectrumParityTests,
  'spectrum-waterfall-wizard': spectrumWaterfallWizardTests,
  'spiral-options': spiralOptionsTests,
  'spiral-parity': spiralParityTests,
  'source-offset-map': sourceOffsetMapTests,
  'mini-location': miniLocationTests,
  events: eventsTests,
  visual: visualTests,
  'visual-image': visualImageTests,
  'png-pixels': pngPixelsTests,
  transport: transportTests,
  metrics: metricsTests,
  io: ioTests,
  reference: referenceTests,
  'visual-matrix': visualMatrixTests,
  'sidebar-manual': sidebarManualTests,
  'external-io-manual': externalIoManualTests,
  'hydra-visual-manual': hydraVisualManualTests,
  'mcp-manual': mcpManualTests,
  'mcp-context-manual': mcpContextManualTests,
  'mcp-runtime': mcpRuntimeTests,
  'mcp-runtime-manual': mcpRuntimeManualTests,
  'label-eval-manual': labelEvalManualTests,
  'completion-wizard': completionWizardTests,
  'completion-doc-wizard': completionDocWizardTests,
  'error-visibility': errorVisibilityTests,
  'full-window-wizard': fullWindowWizardTests,
  'extmarks-wizard': extmarksWizardTests,
  'scaffold-wizard': scaffoldWizardTests,
  'scaffold-style-wizard': scaffoldStyleWizardTests,
  'wizard-resume': wizardResumeTests,
  'samples-wizard': samplesWizardTests,
  'effects-wizard': effectsWizardTests,
  'mixer-wizard': mixerWizardTests,
  'mixer-variant-wizard': mixerVariantWizardTests,
  'mixer-perf-wizard': mixerPerfWizardTests,
  'source-highlight-wizard': sourceHighlightWizardTests,
  'pianoroll-order': pianorollOrderTests,
  'multi-call-wizard': multiCallWizardTests,
  'wizard-colors': wizardColorsTests,
  'terminal-colors': terminalColorsTests,
  'visual-session-audio': visualSessionAudioTests,
  'session-history': sessionHistoryTests,
  'chord-audio-parity': chordAudioParityTests,
  'active-onset': activeOnsetTests,
  'doc-comments': docCommentsTests,
  menu: menuTests,
  'tmp-png': tmpPngTests,
  'full-window-options': fullWindowOptionsTests,
  deps: depsTests,
  'stdio-bounds': stdioBoundsTests,
  'slider-options': sliderOptionsTests,
  'slider-wizard': sliderWizardTests,
  'browser-policy': browserPolicyTests,
  'browser-policy-wizard': browserPolicyWizardTests,
};

/** Comma-separated suite names requested by the environment, or unset. */
const selected = process.env.STRDL_HELPER_TESTS;
/** Suite names to execute, defaulting to every registered suite. */
const names = selected
  ? selected.split(',').map((name) => name.trim()).filter((name) => name.length > 0)
  : Object.keys(suites);

/** Fail fast on any requested suite that is not registered. */
for (const name of names) {
  if (!Object.hasOwn(suites, name)) {
    throw new Error(`unknown helper test suite: ${name}`);
  }
}

/** Flatten the selected suites and execute every case through the harness. */
await run(names.flatMap((name) => suites[name]));
