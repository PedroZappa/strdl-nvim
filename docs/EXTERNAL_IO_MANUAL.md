# External I/O checks (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`,
`make verify` and CI never run the wizard. The deterministic structure checks
live in `tests/helper/external-io-manual.test.mjs`.

## 1. Purpose

The deterministic gate proves that export and I/O requests are validated and
gated with fakes. A real browser can render a WAV locally, grant audio consent,
open an OSC peer and request WebMIDI, but it cannot prove that sound is audible,
that an OSC packet reaches a listener, or that a MIDI device receives a note.
This walk closes that human-visible boundary one step at a time.

The opt-in scripts `make real-export-wav`, `make io-fake-peers` and
`make real-audio-consent` provide the scripted evidence. This wizard wraps them
in the same verdict protocol as the other opt-in walks and adds the cases that
need a human or a device: OSC loopback, the R-96 DAW send path, and real
WebMIDI output. T4 closes the human-visible boundary for routing Strudel audio
into a DAW or virtual sink; its final case carries the R-96 operator verdict.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | local checks | 2 | real WAV export and fake-peer gate behavior |
| T2 | audible consent | 1 | explicit session grant and a short audible set |
| T3 | OSC loopback | 1 | opt-in peer, one packet, then close via `off` |
| T4 | DAW send | 3 | local discovery, session-only picker, audible send |
| STRESS | real MIDI device | 1 | WebMIDI output or an explicit environment skip |

Total: **8 cases**. The deterministic test asserts tier order, increasing steps
inside a tier, strictly increasing complexity across the walk and that STRESS
runs last. Do not skip ahead: an early failure makes later verdicts hard to
interpret. Every case's steps and repeatable commands are embedded as comments
in its generated `.strudel` buffer, so the instructions survive Neovim's
alternate screen. Cases that open Neovim put their in-editor commands at the top
of that buffer so they are visible without scrolling.

## 3. Prerequisites (explicit, one-time)

1. Local helper dependencies and vendored Strudel assets. If missing,
   `make install-runtime` can install them, but that modifies the checkout and
   may use the network: run it only with explicit approval.
2. A local Chromium executable, discovered by `scripts/chromium-env.sh` or set
   as `CHROMIUM_PATH`. No visible browser window is expected.
3. For T2, a working system audio device; for T3, Python 3 for a loopback UDP
   listener; for T4, a virtual output the DAW also sees (a PulseAudio/PipeWire
   null sink, BlackHole or Loopback) and a DAW or sink monitor armed on its
   input; for STRESS, a WebMIDI output device visible to that Chromium. Set it
   up before the walk; this wizard never creates devices or routes audio.
4. Confirm setup with `:checkhealth strdl`.

A missing backend, browser, device or listener gives `skip`, not `fail`: it is
an environment limitation, not a widget regression. A missing packet while the
OSC peer is explicitly enabled, or a silent set after consent was granted, is a
real failure.

## 4. Procedure

From the repository root:

```sh
make external-io-manual        # node scripts/external-io-manual.mjs --run
```

T1–T2 cases run their repeatable `make` command with inherited output. T3, T4
and STRESS open an isolated Neovim dev session on the generated case buffer,
not the default demo pattern: the wizard passes it as `STRDL_SESSION_FILE`.
Every generated buffer opens with an ordered `// Commands (run in order):`
block: shell steps are prefixed
`shell:` and editor steps `nvim:`, so the exact sequence is visible without
scrolling. The numbered steps, expected check and focused `--only` command
follow in the buffer and in the wizard's stdout, printed before the launch and
again after it closes.

Useful flags:

```sh
node scripts/external-io-manual.mjs --list                  # list cases by tier
node scripts/external-io-manual.mjs --only I004 --run        # one case
node scripts/external-io-manual.mjs --tier T1 --run          # one tier
node scripts/external-io-manual.mjs --tier T4 --run          # R-96 DAW send walk
node scripts/external-io-manual.mjs --resume --run           # skip earlier passes
node scripts/external-io-manual.mjs --no-launch --run        # record without launching
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch` and `[q]uit`.
A note may be attached to any case; a failed case asks for a short reason.
Relaunch re-runs the current case without advancing; with `--no-launch` it
repeats the details. Quitting early keeps the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/external-io-manual/results/` (gitignored). Records carry
`version: "strdl/external-io-manual/1"`, an ISO timestamp, `case_id`, `status`
and optional `note` / `title` / `tier`. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test never reads a human verdict as a pass condition.

## 6. Triage

- `fail`: reproduce with the focused `--only` command, then fix with a
  deterministic regression where possible. A failure that depends only on a
  missing local device or backend is a `skip`, not a `fail`.
- `skip`: state the exact environment limitation in the reason; the agent
  separates environment skips from real failures when reading the log. I004 is
  expected to be `skip`: Strudel `.osc()` is unavailable at the pinned version
  and the helper OSC peer is a WebSocket client, not a UDP sender. I005 is also
  normally `skip`: headless Chromium may deny WebMIDI or expose no output port,
  even when a CLI monitor such as ReceiveMIDI has a virtual port open. I006 and
  I008 are also skips when no DAW-visible virtual output exists on the machine;
  a silent DAW meter after `:StrdlEnableAudio` is a real failure.
- `note`: useful observation that does not change the verdict, for example a
  device name or listener port.
- After a human run, the agent reads the JSONL, reports which cases were
  actually executed and closes R-79 (and reopens R-76 only with a real failure)
  in [`ROADMAP.md`](ROADMAP.md) with the recorded evidence. A pass on I008
  closes R-96; an explicit skip is recorded as its environment limitation.
