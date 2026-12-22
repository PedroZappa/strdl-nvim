# Strudel Visualization Integration — Research & Implementation Roadmap


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Project:** `strdl-nvim`
**Subsystem:** Visualization Engine
**Upstream reference:** `@strudel/draw`
**Reference version:** 1.3.0 (latest release observed during research)
**Status:** Research and implementation planning
**Priority:** High
**Target:** Native Neovim visualization with extensible rendering backends

---

# 1. Project Objective

Develop a native visualization subsystem for `strdl-nvim`, using Strudel's
existing visualization ecosystem as its functional and architectural reference.

The objective is to reproduce the most useful Strudel visual feedback
capabilities inside Neovim without requiring a browser or embedding CodeMirror.

The implementation should investigate, document, and adapt the functionality of:

- `@strudel/draw`
- Strudel's pattern and event model.
- Strudel's visual feedback API.
- Strudel's runtime scheduling and animation mechanisms.
- Related audio visualization functionality.
- CodeMirror's integration with inline and background visualizations.

The implementation must distinguish between:

1. Reusable musical visualization logic.
2. Runtime event acquisition and synchronization.
3. Rendering and animation.
4. Neovim-specific presentation.

Do not assume the entire upstream implementation can be reused directly. Much of
it relies on browser APIs, HTML Canvas, and JavaScript runtime behavior.

## Primary architectural objective

Separate visualization calculations from rendering backends.

A visualizer should describe what needs to be drawn. A backend should determine
how that information is presented.

This will allow the same visualization to work with multiple rendering
technologies.

---

# 2. Upstream Package Inventory

Before implementation, inspect the complete upstream source.

Reference locations:

- Package: https://www.npmjs.com/package/@strudel/draw
- Package source: https://codeberg.org/uzu/strudel
- Visual feedback documentation: https://strudel.cc/learn/visual-feedback/
- Pattern reference: https://strudel.cc/reference/
- Published package files: https://app.unpkg.com/@strudel/draw

The published 1.2.6 package inventory observed during research contains the
following files. The package registry reports 1.3.0 as the latest release, so
verify all details against that version before implementation.

## 2.1 Package modules

| Module | Responsibility | Integration priority |
|---|---|---|
| `index.mjs` | Public module exports | Critical |
| `draw.mjs` | Drawing context, scheduling, event collection and painter infrastructure | Critical |
| `pianoroll.mjs` | Piano roll and punchcard visualizations | Critical |
| `animate.mjs` | Pattern-driven geometric animation | Medium |
| `spiral.mjs` | Spiral pattern visualization | Medium |
| `pitchwheel.mjs` | Circular pitch/frequency visualization | Medium |
| `color.mjs` | Color conversion and named color utilities | High |
| `package.json` | Dependencies, exports and package metadata | Critical |
| `LICENSE` | Licensing requirements | Critical |
| `README.md` | Package documentation | High |

The inventory must be reconciled with the latest release rather than treated as
a guaranteed description of version 1.3.0.

---

# 3. Detailed Upstream Component Analysis

## 3.1 `index.mjs` — Public API

Inspect the module's public exports.

In the inspected 1.2.6 release, the entry point exports:

- Animation helpers.
- Color utilities.
- Drawing infrastructure.
- Piano roll functionality.
- Spiral functionality.
- Pitchwheel functionality.

### Tasks

- [ ] Inspect the latest public export surface.
- [ ] Document all exported functions and classes.
- [ ] Identify internal functions that should not become public plugin APIs.
- [ ] Map public functions to corresponding Neovim capabilities.
- [ ] Identify dependencies between exported modules.
- [ ] Record any API changes between inspected and latest releases.

**Deliverable:** Upstream API inventory.

---

## 3.2 `draw.mjs` — Drawing Infrastructure

This is one of the most important modules to study.

It contains the infrastructure responsible for collecting pattern events,
coordinating drawing updates, and managing animation.

### A. Drawing context

Upstream responsibilities:

- Canvas creation.
- Canvas context acquisition.
- Canvas dimensions.
- Device pixel ratio.
- Window resizing.
- Drawing context lifecycle.
- Drawing cleanup.

Browser dependencies include:

- `window`
- `document`
- HTML Canvas.
- CanvasRenderingContext2D.
- `requestAnimationFrame`.

### Neovim implementation

Replace the browser-specific drawing context with a backend-independent
rendering interface.

Tasks:

- [ ] Identify every Canvas API operation used by the package.
- [ ] Separate geometry calculations from Canvas operations.
- [ ] Define a rendering context abstraction.
- [ ] Implement a terminal rendering context.
- [ ] Implement viewport and dimension management.
- [ ] Implement resize handling through Neovim window events.
- [ ] Implement resource cleanup.
- [ ] Ensure rendering is isolated from audio processing.

### B. Pattern drawing

Upstream functionality includes:

- `Pattern.prototype.draw`
- `Pattern.prototype.onPaint`
- `Pattern.prototype.getPainters`
- `cleanupDraw`

The drawing system collects events over a time window and invokes registered
painter callbacks.

Important concepts:

- Lookbehind.
- Lookahead.
- Event history.
- Future event collection.
- Pattern querying.
- Painter registration.
- Animation frame updates.
- Cleanup and cancellation.

### Neovim implementation

Tasks:

- [ ] Investigate the upstream event collection algorithm.
- [ ] Identify how `queryArc()` is used.
- [ ] Understand how historical and future events are retained.
- [ ] Design an equivalent event collection interface.
- [ ] Implement bounded event history.
- [ ] Implement lookahead and lookbehind windows.
- [ ] Implement painter registration.
- [ ] Implement painter removal.
- [ ] Implement deterministic update ordering.
- [ ] Implement explicit cleanup and cancellation.

Do not recreate the browser's global animation-frame state.

Use Neovim's event loop and an appropriate update scheduler.

### C. Framer

The upstream `Framer` manages repeated frame callbacks and cancellation.

Tasks:

- [ ] Document its lifecycle.
- [ ] Identify callback error handling.
- [ ] Define start, stop and cleanup semantics.
- [ ] Implement a Neovim-compatible frame/update scheduler.
- [ ] Ensure errors are reported explicitly.
- [ ] Prevent duplicate active schedulers.
- [ ] Test repeated start/stop operations.

### D. Drawer

The upstream `Drawer` synchronizes drawing with the Strudel scheduler.

Important responsibilities:

- Tracking visible Haps.
- Tracking the last frame.
- Reading scheduler time.
- Calculating lookbehind/lookahead.
- Querying new events.
- Managing painters.
- Starting and stopping drawing.

Tasks:

- [ ] Inspect the complete Drawer implementation.
- [ ] Understand how scheduler time is obtained.
- [ ] Understand how new events enter the visible event collection.
- [ ] Identify how painters are discovered.
- [ ] Map its responsibilities to the Neovim runtime integration.
- [ ] Design a scheduler-independent drawing interface.
- [ ] Implement a native Drawer equivalent.
- [ ] Test event continuity across updates.

### E. Theme

Upstream theme functionality includes foreground, background, caret, selection,
and gutter colors.

Tasks:

- [ ] Inspect the complete theme interface.
- [ ] Separate visualization colors from editor colors.
- [ ] Map visualization colors to Neovim highlight groups.
- [ ] Support colorscheme changes.
- [ ] Provide fallback colors.
- [ ] Avoid assuming every terminal supports true color.

**Deliverable:** Native drawing and event scheduling infrastructure.

---

## 3.3 `pianoroll.mjs` — Piano Roll and Punchcard

**Priority: Critical**

This should be the first major visualizer implemented.

It is also the best starting point for validating the overall Visualization
Engine architecture.

The upstream implementation supports both piano roll and punchcard
representations.

### A. Musical event interpretation

Inspect how upstream extracts musical values from Haps.

Relevant fields and conversions include:

- `note`
- `n`
- `freq`
- `s`
- Velocity.
- Gain.
- Event color.
- Event duration.
- Event start time.
- Clipped event end time.

Relevant upstream conversion functions include:

- `noteToMidi`
- `freqToMidi`

Tasks:

- [ ] Document supported event value types.
- [ ] Document pitch conversion behavior.
- [ ] Document non-pitched event handling.
- [ ] Document velocity and gain handling.
- [ ] Document event color handling.
- [ ] Document missing or malformed value behavior.
- [ ] Preserve event timing and duration.
- [ ] Design a normalized visualization event representation.

Do not assume every event represents a pitched note. Samples and other
non-pitched values must be handled correctly.

### B. Coordinate calculations

The upstream piano roll converts musical time and pitch values into visual
coordinates.

Important concepts:

- Time axis.
- Value/pitch axis.
- Event duration.
- Event start.
- Visible cycle range.
- Playhead location.
- MIDI range.
- Automatic pitch range.
- Folded value representation.
- Horizontal and vertical orientation.

Tasks:

- [ ] Extract the time-to-coordinate calculations.
- [ ] Extract pitch-to-coordinate calculations.
- [ ] Document horizontal orientation.
- [ ] Document vertical orientation.
- [ ] Document folded value behavior.
- [ ] Document MIDI range behavior.
- [ ] Document automatic range calculation.
- [ ] Implement backend-independent geometry calculations.
- [ ] Test coordinate calculations independently of rendering.

### C. Piano roll configuration

Investigate and support the documented options where meaningful.

| Option | Function |
|---|---|
| `cycles` | Number of cycles visible |
| `playhead` | Playhead position |
| `vertical` | Vertical orientation |
| `labels` | Display event labels |
| `flipTime` | Reverse time direction |
| `flipValues` | Reverse value direction |
| `overscan` | Query additional events outside the viewport |
| `hideNegative` | Hide negative-time events |
| `smear` | Preserve visual traces |
| `fold` | Allocate space to observed values |
| `active` | Active event color |
| `inactive` | Inactive event color |
| `background` | Background color |
| `playheadColor` | Playhead color |
| `fill` | Fill inactive events |
| `fillActive` | Fill active events |
| `stroke` | Draw event borders |
| `strokeActive` | Draw active event borders |
| `hideInactive` | Hide inactive events |
| `colorizeInactive` | Preserve event colors for inactive events |
| `fontFamily` | Label font |
| `minMidi` | Minimum pitch |
| `maxMidi` | Maximum pitch |
| `autorange` | Automatic pitch range |

Tasks:

- [ ] Map each option to its upstream implementation.
- [ ] Identify which options make sense in a terminal.
- [ ] Define equivalent terminal configuration.
- [ ] Preserve upstream behavior where practical.
- [ ] Document unsupported or adapted options.
- [ ] Test option combinations.

### D. Active and inactive events

The upstream implementation determines event activity using the current time and
event boundaries.

Tasks:

- [ ] Understand the active-event calculation.
- [ ] Preserve the distinction between active and inactive events.
- [ ] Implement playhead synchronization.
- [ ] Implement event visibility filtering.
- [ ] Implement event color and opacity handling where supported.
- [ ] Implement active-event highlighting in the terminal.
- [ ] Avoid unnecessary redraws when event states have not changed.

### E. Piano roll rendering

Native rendering should support:

- Time progression.
- Pitch rows.
- Note duration.
- Active event highlighting.
- Inactive event representation.
- Playhead.
- Optional labels.
- Folded pitch display.
- Vertical orientation.

Tasks:

- [ ] Design terminal note-cell representation.
- [ ] Design pitch-axis labels.
- [ ] Design time-axis labels.
- [ ] Design playhead representation.
- [ ] Implement horizontal piano roll.
- [ ] Implement vertical piano roll if practical.
- [ ] Implement terminal color handling.
- [ ] Handle narrow windows.
- [ ] Handle large pitch ranges.
- [ ] Handle overlapping events.

### F. Punchcard

Punchcard uses the upstream painter infrastructure and can reuse data used for
mini-notation highlighting.

It differs from piano roll in an important way:

- Piano roll visualizes the pattern directly.
- Punchcard incorporates transformations applied after the punchcard painter is
  attached.

The upstream documentation also identifies punchcard as less resource-intensive
because it can reuse mini-notation highlighting data.

Tasks:

- [ ] Inspect `getPunchcardPainter`.
- [ ] Inspect how `Pattern.prototype.punchcard` registers painters.
- [ ] Understand how transformations affect painter execution.
- [ ] Investigate integration with mini-notation source highlighting.
- [ ] Implement punchcard using shared event data.
- [ ] Avoid duplicate event queries where possible.
- [ ] Validate differences between piano roll and punchcard.

**Deliverable:** Functional native piano roll and punchcard.

---

## 3.4 `spiral.mjs` — Spiral Visualization

**Priority: Medium**

The spiral visualizer represents events through circular and spiral geometry.

Important concepts:

- Polar coordinates.
- Spiral segments.
- Event timing.
- Rotation.
- Playhead position.
- Active and inactive segments.
- Fade behavior.
- Color.
- Thickness.
- Segment caps.
- Spiral spacing.

### Configuration to investigate

- `stretch`
- `size`
- `thickness`
- `cap`
- `inset`
- `playheadColor`
- `playheadLength`
- `playheadThickness`
- `padding`
- `steady`
- `activeColor`
- `inactiveColor`
- `colorizeInactive`
- `fade`
- `logSpiral`

Tasks:

- [ ] Understand polar coordinate calculations.
- [ ] Understand event-to-segment mapping.
- [ ] Understand spiral rotation.
- [ ] Understand active segment determination.
- [ ] Understand fading and opacity.
- [ ] Extract geometry calculations.
- [ ] Design terminal-compatible spiral representation.
- [ ] Implement spiral rendering.
- [ ] Implement playhead.
- [ ] Test multiple cycles and event densities.

Investigate whether terminal characters can provide an acceptable spiral
representation before introducing graphical rendering dependencies.

**Deliverable:** Native spiral visualizer.

---

## 3.5 `pitchwheel.mjs` — Pitchwheel Visualization

**Priority: Medium**

The pitchwheel represents frequencies and pitches in a circular arrangement.

Important upstream concepts:

- MIDI-to-frequency conversion.
- Frequency-to-angle conversion.
- Root frequency.
- Pitch classes.
- Equal divisions of the octave.
- Circular coordinates.
- Event velocity and gain.
- Event colors.
- Polygon and flake modes.

### Configuration to investigate

- `hapcircles`
- `circle`
- `edo`
- `root`
- `thickness`
- `hapRadius`
- `mode`
- `margin`

Tasks:

- [ ] Understand frequency-to-angle conversion.
- [ ] Understand root frequency handling.
- [ ] Understand EDO configuration.
- [ ] Understand circular coordinate calculations.
- [ ] Understand pitch event rendering.
- [ ] Understand polygon mode.
- [ ] Understand flake mode.
- [ ] Implement backend-independent pitchwheel geometry.
- [ ] Implement terminal representation.
- [ ] Test non-12 EDO configurations.
- [ ] Test different root frequencies.

**Deliverable:** Native pitchwheel visualizer.

---

## 3.6 `animate.mjs` — Pattern-Driven Animation

**Priority: Medium / Experimental**

This module enables patterns to generate visual geometric behavior.

Upstream animation parameters include:

- `x`
- `y`
- `w`
- `h`
- `angle`
- `r`
- `fill`
- `smear`

The upstream animation system maps pattern values into geometric primitives.

It supports:

- Rectangles.
- Ellipses.
- Position.
- Size.
- Rotation.
- Radial positioning.
- Fill colors.
- Smear/trailing effects.
- Callback-based drawing.

### Neovim implementation

Tasks:

- [ ] Understand the animation parameter model.
- [ ] Understand pattern-to-geometry conversion.
- [ ] Understand animation timing.
- [ ] Identify browser-only functionality.
- [ ] Separate geometric state from Canvas drawing.
- [ ] Define a generic animation frame model.
- [ ] Implement terminal-compatible geometric animation.
- [ ] Investigate graphical backend support.
- [ ] Implement animation cleanup.
- [ ] Test rapid updates and cancellation.

This subsystem should not be prioritized ahead of piano roll and punchcard.

**Deliverable:** Experimental pattern-driven terminal animation.

---

## 3.7 `color.mjs` — Color Utilities

**Priority: High**

The upstream color module includes:

- Named CSS colors.
- Hexadecimal color conversion.
- Color-to-number conversion.
- Hex-to-number conversion.

Tasks:

- [ ] Inspect the complete named color map.
- [ ] Document accepted color formats.
- [ ] Implement hexadecimal parsing.
- [ ] Implement named color parsing.
- [ ] Define unsupported color behavior.
- [ ] Map colors to Neovim highlight groups.
- [ ] Support terminal color limitations.
- [ ] Preserve event color metadata.
- [ ] Test color conversion.

Do not assume terminal rendering can reproduce arbitrary CSS colors exactly.

Provide sensible fallback behavior.

**Deliverable:** Shared visualization color subsystem.

---

# 4. Visualizations Documented Outside the Core Package Inventory

The Strudel visual feedback documentation describes additional visualizations
that must be investigated separately.

Do not assume these implementations are contained in `@strudel/draw`.

## 4.1 Scope

An oscilloscope visualization of audio in the time domain.

Documented parameters include:

- Alignment.
- Color.
- Thickness.
- Scale.
- Position.
- Trigger threshold.

Investigation tasks:

- [ ] Locate the actual upstream implementation.
- [ ] Identify the audio source.
- [ ] Determine whether it uses an audio analyser.
- [ ] Identify sample-buffer requirements.
- [ ] Identify update frequency.
- [ ] Design an audio-data interface.
- [ ] Investigate terminal waveform rendering.
- [ ] Evaluate graphical backend requirements.

## 4.2 Spectrum

A frequency-domain audio visualization.

Documented parameters include:

- Thickness.
- Speed.
- Minimum dB.
- Maximum dB.

Investigation tasks:

- [ ] Locate the actual upstream implementation.
- [ ] Identify FFT/analyser dependencies.
- [ ] Understand frequency-bin handling.
- [ ] Understand amplitude scaling.
- [ ] Design a spectrum data interface.
- [ ] Implement a terminal spectrum display.
- [ ] Investigate performance constraints.

## 4.3 Mini-Notation Highlighting

Mini-notation highlighting is a separate but closely related visual feedback
capability.

It identifies active source regions while patterns play.

Investigation tasks:

- [ ] Inspect `@strudel/codemirror`.
- [ ] Identify how active mini-notation ranges are produced.
- [ ] Identify how event timing maps to source ranges.
- [ ] Identify the role of pattern painters.
- [ ] Integrate with the existing Strudel mini-notation parser.
- [ ] Implement Neovim extmark-based highlighting.
- [ ] Synchronize highlighting with runtime playback.

This feature belongs primarily to the Editor Engine's decoration infrastructure,
with the Visualization Engine supplying runtime information.

## 4.4 Print

Strudel also provides event-printing functionality.

Investigate:

- Event time.
- Cycle.
- Value.
- Precision.
- Scrollable output.
- Maximum retained lines.

This should integrate with the plugin's Inspector or runtime event panel rather
than being treated as a graphical visualizer.

---

# 5. Visualization Engine Architecture

The Neovim implementation should use a layered architecture.

```text
strdl-nvim/
└── lua/strdl/
    └── visualization/
        ├── init.lua
        ├── config.lua
        ├── state.lua
        │
        ├── core/
        │   ├── events.lua
        │   ├── timeline.lua
        │   ├── coordinates.lua
        │   ├── viewport.lua
        │   ├── scheduler.lua
        │   └── colors.lua
        │
        ├── visualizers/
        │   ├── pianoroll.lua
        │   ├── punchcard.lua
        │   ├── spiral.lua
        │   ├── pitchwheel.lua
        │   ├── animate.lua
        │   ├── scope.lua
        │   └── spectrum.lua
        │
        ├── backends/
        │   ├── interface.lua
        │   ├── terminal/
        │   ├── graphics/
        │   └── canvas/
        │
        ├── runtime/
        │   ├── events.lua
        │   ├── synchronization.lua
        │   └── transport.lua
        │
        └── ui/
            ├── windows.lua
            ├── panels.lua
            └── lifecycle.lua
```

This is a conceptual target, not a mandatory directory structure.

The agent must inspect the existing plugin before choosing the final
organization.

## 5.1 Visualization Core

Responsible for:

- Event representation.
- Time calculations.
- Viewport calculations.
- Coordinate transformations.
- Event filtering.
- Visualization state.
- Shared color handling.

Must not depend on Canvas, terminal rendering, or GUI-specific APIs.

## 5.2 Visualizers

Each visualizer consumes normalized event data and produces backend-independent
drawing instructions.

Examples:

- Piano roll produces note rectangles and a playhead.
- Punchcard produces event markers and timing positions.
- Spiral produces spiral segments.
- Pitchwheel produces circular pitch markers.
- Animation produces geometric primitives.

Visualizers must not manipulate Neovim windows directly.

## 5.3 Rendering Backends

### Terminal backend

Initial priority.

Investigate:

- Neovim buffers.
- Window rendering.
- Highlight groups.
- Extmarks.
- Unicode characters.
- Box-drawing characters.
- Terminal color support.

### Graphics backend

Future priority.

Investigate:

- Kitty Graphics Protocol.
- Sixel.
- Other supported terminal graphics mechanisms.

Do not assume every terminal supports these protocols.

### Canvas backend

Optional future capability.

Investigate whether a browser or external rendering process can be supported
without compromising the native architecture.

It must remain optional.

---

# 6. Runtime and Event Model

Visualization requires reliable access to Strudel's runtime events.

The implementation must investigate the upstream event model before designing
its own.

Important concepts:

- Pattern.
- Hap.
- Whole event time span.
- Event duration.
- Clipped event end.
- Event value.
- Event metadata.
- Event tags.
- Pattern query intervals.
- Scheduler time.
- Active event state.

Tasks:

- [ ] Inspect `@strudel/core` event types.
- [ ] Inspect Pattern query methods.
- [ ] Inspect `queryArc()` behavior.
- [ ] Inspect scheduler time APIs.
- [ ] Determine how events are delivered to Neovim.
- [ ] Define a normalized event interface.
- [ ] Preserve all information needed by the visualizers.
- [ ] Handle overlapping events.
- [ ] Handle negative-time events.
- [ ] Handle pattern replacement.
- [ ] Handle runtime disconnection.
- [ ] Handle playback stop and restart.
- [ ] Avoid stale visual state.

The normalized event representation should be documented before individual
visualizers are implemented.

---

# 7. Source Mapping and Mini-Notation Integration

Source mapping is a shared dependency between visualization and language
intelligence.

The implementation must investigate how runtime events can be associated with
their originating source expressions.

Required capabilities:

- Source buffer identification.
- Source range identification.
- Mini-notation element identification.
- Nested expression handling.
- Pattern transformation awareness.
- Event-to-source association.
- Source range updates after edits.

Tasks:

- [ ] Investigate upstream CodeMirror source mapping.
- [ ] Inspect mini-notation parser output.
- [ ] Identify source-location metadata.
- [ ] Investigate how transformations affect source locations.
- [ ] Define source mapping interfaces.
- [ ] Integrate with the existing mini-notation parser.
- [ ] Integrate with Tree-sitter where appropriate.
- [ ] Expose source ranges to the Editor Engine.
- [ ] Implement extmark-based active event highlighting.

Do not implement an independent parser inside the Visualization Engine.

---

# 8. Rendering Backend Interface

Define a minimal backend contract.

The contract should support operations equivalent to:

- Begin frame.
- Clear frame.
- Draw rectangle.
- Draw line.
- Draw circle.
- Draw polygon.
- Draw text.
- Apply color.
- Apply opacity where supported.
- End frame.
- Resize.
- Cleanup.

The exact interface must be derived from the visualizers' actual needs.

Do not implement a large general-purpose graphics framework prematurely.

Tasks:

- [ ] Inspect all upstream drawing operations.
- [ ] Create a drawing-operation inventory.
- [ ] Identify operations needed by each visualizer.
- [ ] Define the minimum backend interface.
- [ ] Implement the terminal backend.
- [ ] Validate backend independence.
- [ ] Add graphical operations only when required.

---

# 9. Implementation Roadmap

## Phase 0 — Upstream Research and Compatibility Audit

**Priority: Critical**

No implementation before the source investigation is complete.

Tasks:

- [ ] Inspect the latest `@strudel/draw` release.
- [ ] Inspect the full source of every module.
- [ ] Inspect package dependencies.
- [ ] Inspect package exports.
- [ ] Inspect upstream visual feedback documentation.
- [ ] Inspect `@strudel/core`.
- [ ] Inspect `@strudel/codemirror`.
- [ ] Locate scope and spectrum implementations.
- [ ] Document browser-specific dependencies.
- [ ] Document upstream public APIs.
- [ ] Document upstream license obligations.
- [ ] Create an upstream-to-Neovim feature matrix.

Deliverables:

- Upstream research document.
- Module dependency map.
- Browser API dependency inventory.
- Feature parity matrix.
- Licensing assessment.

## Phase 1 — Visualization Foundation

**Priority: Critical**

Tasks:

- [ ] Establish Visualization Engine initialization.
- [ ] Define configuration.
- [ ] Define normalized event model.
- [ ] Implement timeline calculations.
- [ ] Implement viewport management.
- [ ] Implement coordinate transformations.
- [ ] Implement visualization state.
- [ ] Define rendering backend interface.
- [ ] Implement terminal backend foundation.
- [ ] Implement backend lifecycle management.
- [ ] Implement visualization scheduling.

Acceptance criteria:

- The core operates independently of rendering.
- Event data can be consumed without browser APIs.
- The terminal backend can render basic geometric primitives.
- Visualizers can be registered independently.
- Cleanup is deterministic.

## Phase 2 — Shared Event and Drawing Infrastructure

**Priority: Critical**

Tasks:

- [ ] Implement event collection.
- [ ] Implement event history.
- [ ] Implement lookahead/lookbehind.
- [ ] Implement painter registration.
- [ ] Implement painter lifecycle.
- [ ] Implement update scheduling.
- [ ] Implement frame invalidation.
- [ ] Implement drawing cleanup.
- [ ] Implement runtime synchronization.

Acceptance criteria:

- Multiple visualizers can consume the same event data.
- Events are not unnecessarily queried repeatedly.
- Playback updates do not block Neovim.
- Stale events and visual states are removed correctly.

## Phase 3 — Piano Roll

**Priority: Critical**

Tasks:

- [ ] Implement musical value extraction.
- [ ] Implement note/frequency conversion.
- [ ] Implement time coordinates.
- [ ] Implement pitch coordinates.
- [ ] Implement event duration rendering.
- [ ] Implement active/inactive states.
- [ ] Implement playhead.
- [ ] Implement pitch range.
- [ ] Implement autorange.
- [ ] Implement labels.
- [ ] Implement horizontal mode.
- [ ] Investigate vertical mode.
- [ ] Implement configuration.
- [ ] Add parity tests.

Acceptance criteria:

- Musical events are represented accurately.
- Pitch and duration are distinguishable.
- The playhead follows runtime time.
- The visualization adapts to window dimensions.
- Rendering remains responsive.

## Phase 4 — Punchcard

**Priority: Critical**

Tasks:

- [ ] Implement punchcard painter.
- [ ] Integrate painter data with runtime events.
- [ ] Investigate mini-notation data reuse.
- [ ] Preserve post-painter transformations.
- [ ] Implement active/inactive event rendering.
- [ ] Implement labels and configuration.
- [ ] Test differences against piano roll.

Acceptance criteria:

- Punchcard correctly reflects transformed patterns.
- Shared event data is reused where possible.
- Rendering is efficient.
- Source highlighting can eventually consume the same information.

## Phase 5 — Spiral and Pitchwheel

**Priority: Medium**

Tasks:

- [ ] Implement spiral geometry.
- [ ] Implement spiral event mapping.
- [ ] Implement spiral playhead.
- [ ] Implement spiral configuration.
- [ ] Implement pitchwheel geometry.
- [ ] Implement frequency-to-angle conversion.
- [ ] Implement EDO support.
- [ ] Implement root frequency.
- [ ] Implement flake mode.
- [ ] Implement polygon mode.
- [ ] Add tests.

## Phase 6 — Pattern Animation

**Priority: Medium**

Tasks:

- [ ] Implement animation parameter model.
- [ ] Implement geometric primitive generation.
- [ ] Implement pattern-driven movement.
- [ ] Implement animation scheduling.
- [ ] Implement rectangle rendering.
- [ ] Implement ellipse rendering.
- [ ] Investigate rotation and radial positioning.
- [ ] Implement animation cancellation.
- [ ] Evaluate graphical backend support.

## Phase 7 — Audio Visualizations

**Priority: Medium / Dependent on Audio Integration**

Tasks:

- [ ] Locate upstream scope implementation.
- [ ] Locate upstream spectrum implementation.
- [ ] Investigate audio analyser interfaces.
- [ ] Define audio sample data interface.
- [ ] Implement waveform visualization.
- [ ] Implement spectrum visualization.
- [ ] Implement terminal representations.
- [ ] Evaluate update frequency and performance.

Do not derive audio waveforms from pattern events. Audio visualizations require
actual audio signal data.

## Phase 8 — Editor Integration

**Priority: High**

Tasks:

- [ ] Integrate visualizers with the Editor Engine.
- [ ] Support floating-window presentation.
- [ ] Support dedicated visualization buffers.
- [ ] Support split-panel presentation.
- [ ] Integrate active event highlighting.
- [ ] Integrate mini-notation highlighting.
- [ ] Integrate Inspector information.
- [ ] Implement contextual visualization commands.
- [ ] Implement per-buffer configuration.

## Phase 9 — Advanced Rendering Backends

**Priority: Exploratory**

Tasks:

- [ ] Investigate Kitty Graphics Protocol.
- [ ] Investigate Sixel support.
- [ ] Prototype higher-resolution rendering.
- [ ] Compare terminal backend performance.
- [ ] Investigate external Canvas rendering.
- [ ] Define backend capability detection.
- [ ] Provide graceful fallback.

---

# 10. Testing and Validation

Every visualizer must have independent tests for its calculations and rendering
behavior.

## Unit tests

- [ ] Note conversion.
- [ ] Frequency conversion.
- [ ] Time mapping.
- [ ] Pitch mapping.
- [ ] Coordinate transformations.
- [ ] Event activity.
- [ ] Event filtering.
- [ ] Viewport calculations.
- [ ] Color conversion.
- [ ] Geometry generation.

## Integration tests

- [ ] Runtime event ingestion.
- [ ] Scheduler synchronization.
- [ ] Event history.
- [ ] Painter registration.
- [ ] Painter cleanup.
- [ ] Multiple simultaneous visualizers.
- [ ] Buffer lifecycle.
- [ ] Window lifecycle.
- [ ] Playback stop/restart.
- [ ] Runtime disconnection.

## Performance tests

- [ ] High event density.
- [ ] Rapid playback updates.
- [ ] Large cycle windows.
- [ ] Large pitch ranges.
- [ ] Multiple active visualizers.
- [ ] Repeated buffer resizing.
- [ ] Long-running playback.
- [ ] Terminal redraw overhead.

Measure update latency and rendering cost before attempting complex
optimization.

---

# 11. Licensing and Upstream Compatibility

The inspected published package declares AGPL-3.0-or-later.

Before copying or adapting upstream source:

- [ ] Inspect the complete license.
- [ ] Determine whether the implementation will reuse upstream source code.
- [ ] Determine whether a clean-room reimplementation is more appropriate.
- [ ] Document attribution requirements.
- [ ] Document applicable distribution obligations.
- [ ] Preserve license notices where required.
- [ ] Review compatibility with the plugin's chosen license.

Do not assume that using the same API or reproducing functionality automatically
has the same licensing implications as copying implementation code.

Keep upstream compatibility separate from implementation reuse.

The project should prioritize compatible behavior and event semantics, not
unnecessary source-level coupling.

---

# 12. Engineering Principles

Follow the project's global engineering standards.

In particular:

- Prefer simplicity and maintainability.
- Avoid premature abstraction.
- Avoid unnecessary dependencies.
- Do not duplicate Strudel's parser or runtime.
- Keep visualization calculations independent of rendering.
- Keep audio processing independent of UI rendering.
- Handle errors explicitly.
- Avoid blocking Neovim's event loop.
- Make resource lifecycles explicit.
- Preserve existing plugin functionality.
- Test behavior rather than implementation details.
- Document assumptions and upstream differences.

Do not create all proposed modules before their requirements are understood.

---

# 13. Instructions for OpenCode

This document is a research and roadmap specification, not authorization to
immediately implement every feature.

Start by inspecting the current `strdl-nvim` repository and its existing
architecture.

Then:

1. Inspect the latest upstream `@strudel/draw` source.
2. Reconcile the package inventory with the actual latest release.
3. Inspect the related Strudel packages.
4. Identify which features already exist in `strdl-nvim`.
5. Identify overlap with the Editor Engine, Inspector, LSP, Tree-sitter and
   runtime subsystems.
6. Identify architectural dependencies.
7. Update the existing project roadmap.
8. Add or update technical planning documentation where appropriate.
9. Preserve existing project decisions and completed work.
10. Do not implement the visualization engine during this initial roadmap
    update.

The roadmap update must distinguish:

- Verified upstream functionality.
- Proposed Neovim equivalents.
- Features requiring additional research.
- Features blocked by runtime or audio integration.
- Features that are optional or exploratory.

Do not invent upstream APIs or claim that a feature exists in `@strudel/draw`
without verifying its implementation.

### Expected output

After updating the project documentation, report:

- Existing architecture findings.
- Verified upstream module inventory.
- Upstream dependency map.
- Browser-specific functionality requiring replacement.
- Proposed Neovim architecture.
- Feature implementation phases.
- Existing subsystem overlaps.
- Licensing considerations.
- Modified documentation.
- Recommended first implementation milestone.

**Roadmap status:** this research specification is now mapped to
[`ROADMAP.md`](../../ROADMAP.md) items R-65–R-71, with the phased implementation
plan in [`VISUALIZATION_ENGINE_PLAN.md`](VISUALIZATION_ENGINE_PLAN.md) and the
pending architecture decision in
[`adr/0042-layered-visualization-engine.md`](../../adr/0042-layered-visualization-engine.md).
No visualization engine code is authorized by this document alone.

**Recommended first implementation milestone: Phase 0 — Upstream Research and
Compatibility Audit.**

Only proceed to Phase 1 after the upstream behavior and the existing plugin
architecture have been reconciled.

---

# 14. Definition of Success

The completed initiative should provide `strdl-nvim` with a native, modular
visualization framework capable of representing Strudel patterns, musical events
and audio information.

The initial success criteria are:

1. Native piano roll.
2. Native punchcard.
3. Accurate playback synchronization.
4. Shared event infrastructure.
5. Editor-integrated mini-notation feedback.
6. Extensible rendering backends.

Long-term success includes spiral, pitchwheel, pattern animation, scope,
spectrum and other visual feedback capabilities.

The result should feel like a native live-coding environment, not a browser
editor awkwardly reproduced inside a terminal.
