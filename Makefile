# Makefile — strdl.nvim
#
# Convenience wrapper around repository-local commands. The authoritative
# sources are SPEC.md, docs/IMPLEMENTATION_PLAN.md, docs/TEST_PLAN.md,
# docs/PLUGIN_SKELETON.md, doc/strdl.txt, and tests/run.sh. This file groups
# and delegates; it does not duplicate validation logic.
#
# Read-only inspection needs no approval; changing it does.

#==============================================================================#
#                                  CONFIG                                      #
#==============================================================================#

NVIM ?= nvim
# Extra arguments forwarded to Neovim by `make dev-nvim`, e.g. NVIM_ARGS='file.strudel'
NVIM_ARGS ?=
TEST_RUNNER := tests/run.sh
LAYER_NAMES := all unit lsp runtime visual visualization picker observability workspace io ux session integration
DOC_DIR := doc
DOC_TAGS := $(DOC_DIR)/tags
LUA_GLOB := **/*.lua
SHELLCHECK := runtime-helper/.tools/shellcheck

# Colors. tput is silenced when TERM is unset (CI, headless shells), leaving
# escape sequences empty without polluting every make invocation.
B = $(shell tput bold 2>/dev/null)
RED = $(shell tput setaf 1 2>/dev/null)
GRN = $(shell tput setaf 2 2>/dev/null)
YEL = $(shell tput setaf 3 2>/dev/null)
BLU = $(shell tput setaf 4 2>/dev/null)
MAG = $(shell tput setaf 5 2>/dev/null)
CYA = $(shell tput setaf 6 2>/dev/null)
D = $(shell tput sgr0 2>/dev/null)

_SUCCESS = [$(GRN)SUCCESS$(D)]
_INFO    = [$(BLU)INFO$(D)]

.DEFAULT_GOAL := help

#==============================================================================#
#                                  RULES                                       #
#==============================================================================#

.PHONY: help test test-layer syntax shell-check md-width-check check verify health perf-advisory \
	dev-session dev-nvim dev-config visual-session visual-matrix \
	visual-matrix-generate sidebar-session sidebar-manual external-io-manual \
	hydra-visual-manual mcp-manual label-eval-manual extmarks-wizard \
	multi-call-wizard pianoroll-parity \
	pitchwheel-parity animate-parity real-scaffold scaffold-wizard source-highlight-wizard \
	punchcard-parity scope-parity spectrum-parity spiral-parity \
	real-engine-smoke real-engine-perf real-engine-controls real-engine-hydra \
	visual-engine-baseline \
	real-engine-inline real-native-img real-audio-consent real-export-wav \
	io-fake-peers real-pianoroll-matrix real-punchcard-matrix \
	real-scope-matrix real-scope-waveform real-spectrum-matrix real-spectrum-bars \
	real-spiral-matrix real-pitchwheel-matrix real-animate-lifecycle \
	helper-refresh install-runtime install-dev-deps vendor-strudel \
	reference-refresh bootstrap parser-install docs-tags docs-check types-check clean

##@ Help 󰛵

help: ## Display this help page
	@awk 'BEGIN {FS = ":.*##"; \
			printf "\n=> Usage:\n\tmake $(GRN)<target>$(D)\n"} \
		/^[a-zA-Z_0-9-]+:.*?##/ { \
			printf "\t$(GRN)%-18s$(D) %s\n", $$1, $$2 } \
		/^##@/ { \
			printf "\n=> %s\n", substr($$0, 5) } ' Makefile

##@ Testing 🧪

test: ## Run all deterministic Lua and Node helper specs via tests/run.sh
	@echo "$(YEL)Running headless tests...$(D)"
	@$(TEST_RUNNER)
	@echo "$(YEL)* $(_SUCCESS) Tests completed$(D)"

test-layer: ## Run one named layer via tests/run.sh; set LAYER=<name>
	@if [ -z "$(LAYER)" ]; then echo "Set LAYER to one of: $(LAYER_NAMES)"; exit 1; fi
	@echo "$(YEL)Running test layer $(LAYER)...$(D)"
	@$(TEST_RUNNER) "$(LAYER)"
	@echo "$(YEL)* $(_SUCCESS) Layer completed$(D)"

##@ Verification ✅

syntax: ## Parse every Lua file with Neovim's Lua runtime
	@echo "$(YEL)Parsing Lua files...$(D)"
	@$(NVIM) --headless --noplugin -u NONE \
		--cmd 'lua local files = vim.fn.glob("$(LUA_GLOB)", true, true); assert(#files > 0, "no Lua files found"); for _, file in ipairs(files) do assert(loadfile(file), file) end; print("[syntax] " .. #files .. " Lua files parsed")' \
		-c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Lua syntax clean$(D)"

shell-check: ## Lint every tracked shell script with the pinned ShellCheck (warning severity)
	@echo "$(YEL)Linting shell scripts...$(D)"
	@test -x "$(SHELLCHECK)" || \
		{ echo "$(RED)Pinned ShellCheck is missing; run: make install-dev-deps$(D)"; exit 1; }
	@$(SHELLCHECK) -S warning $$(git ls-files '*.sh')
	@echo "$(YEL)* $(_SUCCESS) Shell scripts clean$(D)"

md-width-check: ## Check that tracked Markdown prose stays within 80 columns
	@echo "$(YEL)Checking Markdown prose width...$(D)"
	@node scripts/md-width.mjs --check
	@echo "$(YEL)* $(_SUCCESS) Markdown prose is within 80 columns$(D)"

check: syntax test docs-check types-check md-width-check ## Run Lua syntax, headless tests, doc, type and width coverage
	@echo "$(YEL)Checking tracked-file whitespace...$(D)"
	@git diff --check
	@echo "$(YEL)* $(_SUCCESS) Correctness checks passed$(D)"

health: ## Run a structured :checkhealth strdl report in headless Neovim
	@echo "$(YEL)Running health report...$(D)"
	@$(NVIM) --headless --noplugin -u NONE --cmd 'set rtp+=.' \
		-c 'lua require("strdl").setup({ config_version = 1 })' \
		-c 'lua local function emit(prefix) return function(message) print(prefix .. tostring(message)) end end; local original = vim.health; vim.health = { start = emit("[strdl] "), ok = emit("  OK    "), warn = emit("  WARN  "), error = emit("  ERROR "), info = emit("  INFO  ") }; require("strdl").checkhealth(); vim.health = original' \
		-c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Health report completed$(D)"

verify: check health ## Run check plus the structured health report
	@echo "$(YEL)* $(_INFO) Verification gate completed$(D)"

types-check: ## Type-check non-vendored JavaScript with TypeScript
	@echo "$(YEL)Type-checking non-vendored JavaScript...$(D)"
	@test -x runtime-helper/node_modules/.bin/tsc || \
		{ echo "$(RED)TypeScript is not installed; run: cd runtime-helper && npm ci --ignore-scripts --omit=optional$(D)"; exit 1; }
	@runtime-helper/node_modules/.bin/tsc -p jsconfig.json --pretty false
	@echo "$(YEL)* $(_SUCCESS) JavaScript types clean$(D)"

perf-advisory: ## Run local advisory timing measurement; never gates check or verify
	@echo "$(YEL)Running advisory performance measurement (not a CI gate)...$(D)"
	@$(NVIM) --headless --noplugin -u tests/minimal_init.lua \
		-c 'luafile tests/advisory/perf.lua' -c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Advisory measurement completed$(D)"

##@ Sessions 🖥

dev-session: ## Launch an isolated interactive Neovim session for feature checks
	@echo "$(YEL)Starting controlled strdl.nvim dev session...$(D)"
	@sh scripts/dev-session.sh

dev-nvim: ## Launch Neovim with your config but this checkout's strdl.nvim; NVIM_ARGS for extra args
	@NVIM_BIN="$(NVIM)" sh scripts/nvim-dev.sh $(NVIM_ARGS)

dev-config: ## Print a portable dev config using published npm packages; no install or build
	@sh scripts/local-dev.sh

visual-session: ## Launch an isolated interactive Neovim image-only visual check
	@echo "$(YEL)Starting controlled strdl.nvim visual session...$(D)"
	@sh scripts/visual-session.sh

visual-matrix: ## Opt-in interactive visual widget matrix wizard; never part of check or verify
	@node scripts/visual-matrix.mjs --run

visual-matrix-generate: ## Regenerate visual matrix .strudel fixtures and manifest
	@node scripts/visual-matrix.mjs --generate

sidebar-session: ## Launch an isolated Neovim session with the opt-in sidebar enabled
	@sh scripts/sidebar-session.sh

sidebar-manual: ## Opt-in interactive sidebar UX checklist wizard; never part of check or verify
	@node scripts/sidebar-manual.mjs --run

external-io-manual: ## Opt-in interactive external I/O checklist wizard; never part of check or verify
	@node scripts/external-io-manual.mjs --run

hydra-visual-manual: ## Opt-in human walk of real Hydra inline frames; never part of check or verify
	@node scripts/hydra-visual-manual.mjs --run

mcp-manual: ## Opt-in human walk of the real strudel-mcp client; never part of check or verify
	@node scripts/mcp-manual.mjs --run

label-eval-manual: ## Opt-in human walk of labelled-pattern evaluation; never part of check or verify
	@node scripts/label-eval-manual.mjs --run

extmarks-wizard: ## Opt-in progressive current-note extmark walk, ending in stress; never part of check or verify
	@node scripts/extmarks-wizard.mjs --run

multi-call-wizard: ## Opt-in progressive multi-call-per-line visual walk, ending in stress; never part of check or verify
	@node scripts/multi-call-wizard.mjs --run

chord-audio-parity: ## Opt-in chord-sound and extmark parity walk; never part of check or verify
	@node scripts/chord-audio-parity.mjs --run

pianoroll-parity: ## Opt-in progressive piano-roll parity walk, ending in stress; never part of check or verify
	@node scripts/pianoroll-parity.mjs --run

pitchwheel-parity: ## Opt-in progressive pitchwheel parity walk, ending in stress; never part of check or verify
	@node scripts/pitchwheel-parity.mjs --run

animate-parity: ## Deferred: opt-in animate parity walk held until upstream Pattern.animate is stable; not for v1.0.0
	@node scripts/animate-parity.mjs --run

punchcard-parity: ## Opt-in progressive punchcard parity walk, ending in stress; never part of check or verify
	@node scripts/punchcard-parity.mjs --run

scope-parity: ## Opt-in progressive inline scope parity walk, ending in stress; never part of check or verify
	@node scripts/scope-parity.mjs --run

spectrum-parity: ## Opt-in progressive inline spectrum parity walk, ending in stress; never part of check or verify
	@node scripts/spectrum-parity.mjs --run

spiral-parity: ## Opt-in progressive inline spiral parity walk, ending in stress; never part of check or verify
	@node scripts/spiral-parity.mjs --run

##@ Opt-in real-engine checks 🔬

real-engine-smoke: ## Opt-in real hidden-engine smoke; never part of check or verify
	@echo "$(YEL)Running opt-in real headless engine smoke...$(D)"
	@STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh

real-engine-perf: ## Opt-in real frame/eval/metrics verification; never part of check or verify
	@echo "$(YEL)Running opt-in real engine performance verification...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/real_engine_perf.mjs

real-engine-controls: ## Opt-in real eval/stop/panic verification; never part of check or verify
	@echo "$(YEL)Running opt-in real engine control verification...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/real_engine_controls.mjs

real-engine-hydra: ## Opt-in real Hydra capture verification; never part of check or verify
	@echo "$(YEL)Running opt-in real Hydra capture verification...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/real_engine_hydra.mjs

visual-engine-baseline: ## Opt-in real-frame and Neovim image baseline; advisory, never gates
	@echo "$(YEL)Running opt-in visual engine baseline...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/visual_engine_baseline.mjs

real-engine-inline: ## Opt-in real inline visual verification; never part of check or verify
	@echo "$(YEL)Running opt-in real inline visual verification...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/real_inline.mjs

real-scaffold: ## Opt-in real-engine scaffold evaluation check; never part of check or verify
	@echo "$(YEL)Running opt-in real scaffold verification...$(D)"
	@STRDL_REAL_ENGINE=1 node tests/integration/real_scaffold.mjs

scaffold-wizard: ## Opt-in human scaffold walk; never part of check or verify
	@echo "$(YEL)Starting opt-in scaffold wizard...$(D)"
	@node scripts/scaffold-wizard.mjs --run

source-highlight-wizard: ## Opt-in human source-highlight walk; never part of check or verify
	@echo "$(YEL)Starting opt-in source-highlight wizard...$(D)"
	@node scripts/source-highlight-wizard.mjs --run

real-native-img: ## Opt-in Neovim 0.13 vim.ui.img contract check; never part of check or verify
	@echo "$(YEL)Running opt-in native image check...$(D)"
	@STRDL_REAL_NATIVE_IMG=1 sh tests/integration/real_native_img.sh

real-audio-consent: ## Opt-in real audio consent and audible-set check; operator confirms sound; never gated
	@echo "$(YEL)Running opt-in real audio consent check...$(D)"
	@STRDL_REAL_AUDIO=1 node tests/integration/real_audio_consent.mjs

real-export-wav: ## Opt-in real local WAV export check; never part of check or verify
	@echo "$(YEL)Running opt-in real WAV export check...$(D)"
	@STRDL_REAL_EXPORT_WAV=1 node tests/integration/real_export_wav.mjs

io-fake-peers: ## Opt-in fake-peer OSC/MIDI/export gate smoke; never part of check or verify
	@echo "$(YEL)Running opt-in fake I/O peer smoke...$(D)"
	@STRDL_IO_PEERS=1 $(NVIM) --headless --noplugin -u NONE -i NONE -l tests/integration/io_fake_peers.lua

real-pianoroll-matrix: ## Opt-in systematic _pianoroll settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in pianoroll settings matrix...$(D)"
	@STRDL_REAL_PIANOROLL=1 node tests/integration/real_pianoroll_matrix.mjs

real-punchcard-matrix: ## Opt-in systematic _punchcard settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in punchcard settings matrix...$(D)"
	@STRDL_REAL_PUNCHCARD=1 node tests/integration/real_punchcard_matrix.mjs

real-scope-matrix: ## Opt-in systematic _scope settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in scope settings matrix...$(D)"
	@STRDL_REAL_SCOPE=1 node tests/integration/real_scope_matrix.mjs

real-scope-waveform: ## Opt-in live two-scope waveform check with session audio consent; never part of check or verify
	@echo "$(YEL)Running opt-in scope waveform check...$(D)"
	@STRDL_REAL_SCOPE_WAVEFORM=1 node tests/integration/real_scope_waveform.mjs

real-spectrum-matrix: ## Opt-in systematic _spectrum settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in spectrum settings matrix...$(D)"
	@STRDL_REAL_SPECTRUM=1 node tests/integration/real_spectrum_matrix.mjs

real-spectrum-bars: ## Opt-in live two-spectrum bar check with session audio consent; never part of check or verify
	@echo "$(YEL)Running opt-in spectrum bars check...$(D)"
	@STRDL_REAL_SPECTRUM_BARS=1 node tests/integration/real_spectrum_bars.mjs

real-spiral-matrix: ## Opt-in systematic _spiral settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in spiral settings matrix...$(D)"
	@STRDL_REAL_SPIRAL=1 node tests/integration/real_spiral_matrix.mjs

real-pitchwheel-matrix: ## Opt-in systematic _pitchwheel settings render check; never part of check or verify
	@echo "$(YEL)Running opt-in pitchwheel settings matrix...$(D)"
	@STRDL_REAL_PITCHWHEEL=1 node tests/integration/real_pitchwheel_matrix.mjs

real-animate-lifecycle: ## Opt-in animated frame change and cleanup check; never part of check or verify
	@echo "$(YEL)Running opt-in animate lifecycle check...$(D)"
	@STRDL_REAL_ANIMATE=1 node tests/integration/real_animate_lifecycle.mjs

##@ Runtime & tooling 📦

install-dev-deps: ## Opt-in: install pinned dev tools from the lockfile, including ShellCheck
	@echo "$(YEL)Installing pinned dev tools...$(D)"
	@npm ci --ignore-scripts --omit=optional --prefix runtime-helper
	@node runtime-helper/install-shellcheck.mjs
	@echo "$(YEL)* $(_SUCCESS) Dev tools ready$(D)"

helper-refresh: ## Opt-in: reinstall helper dependencies from the lockfile and re-vendor assets
	@echo "$(YEL)Refreshing helper dependencies from runtime-helper/package-lock.json...$(D)"
	@npm ci --prefix runtime-helper
	@$(MAKE) vendor-strudel
	@echo "$(YEL)* $(_SUCCESS) Helper dependencies and vendored assets refreshed$(D)"

install-runtime: helper-refresh ## Opt-in: install the helper deps and vendored Strudel/Hydra assets
	@echo "$(YEL)* $(_INFO) Runtime assets are ready; no install happens in setup()$(D)"

vendor-strudel: ## Copy installed Strudel ESM builds into public/vendor
	@echo "$(YEL)Vendoring local Strudel packages...$(D)"
	@node runtime-helper/vendor-strudel.mjs
	@echo "$(YEL)* $(_SUCCESS) Strudel assets vendored$(D)"

reference-refresh: vendor-strudel ## Opt-in: rebuild the offline editor reference dataset
	@echo "$(YEL)Building offline reference data from the vendored Strudel docs...$(D)"
	@node scripts/build-reference.mjs
	@echo "$(YEL)* $(_SUCCESS) Offline reference data rebuilt$(D)"

bootstrap: ## Opt-in install of pinned LSP + parser into the Neovim data directory
	@echo "$(YEL)Bootstrapping pinned Strudel tooling (network access required)...$(D)"
	@$(NVIM) --headless --noplugin -u NONE --cmd 'set rtp+=.' \
		-c 'lua require("strdl").setup({ config_version = 1 })' \
		-c 'lua local r = require("strdl.bootstrap").run({ assume_yes = true }); assert(r.ok, tostring(r.message)); print("[bootstrap] " .. tostring(r.message))' \
		-c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Bootstrap completed$(D)"

parser-install: ## Build the pinned parser; opt-in network and compiler side effects
	@echo "$(YEL)Building pinned Tree-sitter parser...$(D)"
	@$(NVIM) --headless --noplugin -u NONE --cmd 'set rtp+=.' \
		-c 'lua require("strdl").setup({ config_version = 1 })' \
		-c 'lua local ok, result = require("strdl.ts").install(); assert(ok, tostring(result)); print("[parser] ready at " .. tostring(type(result) == "table" and result.parser_path or result))' \
		-c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Parser installed$(D)"

##@ Documentation 📚

docs-tags: ## Generate Vim help tags in doc/tags
	@echo "$(YEL)Generating Vim help tags...$(D)"
	@$(NVIM) --headless --noplugin -u NONE -c 'helptags $(DOC_DIR)' -c 'qa!'
	@echo "$(YEL)* $(_SUCCESS) Help tags generated$(D)"

docs-check: ## Verify module and function doc blocks in all non-vendored Lua/JS files
	@echo "$(YEL)Checking in-code documentation coverage...$(D)"
	@node scripts/check-doc-comments.mjs
	@echo "$(YEL)* $(_SUCCESS) Documentation coverage complete$(D)"

##@ Cleanup 🧹

clean: ## Remove generated helptags
	@echo "$(YEL)Removing generated output...$(D)"
	@$(RM) $(DOC_TAGS)
	@echo "$(YEL)* $(_SUCCESS) Generated output removed$(D)"
