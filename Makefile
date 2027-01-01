# Makefile — strdl.nvim
#
# Convenience wrapper around repository-local commands. Ownership is defined
# once in AGENTS.md; tests/run.sh and the named scripts own the actual logic.
# This file groups and delegates; it does not duplicate validation logic.
#
# Read-only inspection needs no approval; changing it does.

#==============================================================================#
#                                  CONFIG                                      #
#==============================================================================#

NVIM ?= nvim
export NVIM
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

.PHONY: help test test-layer syntax shell-check md-width-check check verify health perf-advisory perf-scale perf-latency \
	dev-session dev-nvim dev-config visual-session visual-matrix \
	visual-matrix-generate sidebar-session sidebar-manual external-io-manual \
	hydra-visual-manual mcp-manual label-eval-manual completion-wizard completion-doc-wizard \
	full-window-wizard extmarks-wizard \
	slider-wizard browser-policy-wizard \
	multi-call-wizard chord-audio-parity pianoroll-parity \
	pitchwheel-parity real-scaffold real-effects real-mixer scaffold-wizard \
	scaffold-style-wizard samples-wizard effects-wizard mixer-wizard \
	mixer-variant-wizard mixer-perf-wizard source-highlight-wizard scaffold-setup-wizard \
	genre-presets-wizard voices-wizard \
	punchcard-parity scope-parity spectrum-parity spectrum-waterfall-wizard \
	spiral-parity \
	real-engine-smoke real-engine-perf real-engine-controls real-engine-hydra \
	visual-engine-baseline \
	real-engine-inline real-full-window real-sample-network real-native-img real-audio-consent real-export-wav \
	io-fake-peers real-pianoroll-matrix real-punchcard-matrix \
	real-scope-matrix real-scope-waveform real-spectrum-matrix real-spectrum-bars \
	real-spectrum-waterfall real-print-bridge real-websocket-bridge \
	real-composite-perf \
	real-spiral-matrix real-pitchwheel-matrix real-animate-lifecycle real-gm-fonts \
	real-genre-presets real-genre-audio \
	wizard real-check \
	helper-refresh install-runtime install-dev-deps vendor-strudel \
	sound-voices-refresh gm-voices-refresh reference-refresh bootstrap parser-install docs-tags docs-check types-check clean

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

perf-latency: ## Opt-in p50/p95/p99 baseline (eval, auto-eval, muted endpoint); never gates
	@echo "$(YEL)Running opt-in latency baseline (not a CI gate)...$(D)"
	@$(NVIM) --headless --noplugin -u tests/minimal_init.lua \
		-c 'luafile tests/advisory/perf.lua' -c 'qa!'
	@node scripts/latency-baseline.mjs
	@echo "$(YEL)* $(_SUCCESS) Latency baseline completed$(D)"

perf-scale: ## Run scale-dependent advisory benchmarks; never gates check or verify
	@echo "$(YEL)Running local scale benchmarks (not a CI gate)...$(D)"
	@$(NVIM) --headless --noplugin -u tests/minimal_init.lua \
		-c 'luafile tests/advisory/scale.lua' -c 'qa!'
	@node tests/advisory/scale-node.mjs
	@echo "$(YEL)* $(_SUCCESS) Scale benchmark completed$(D)"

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

visual-matrix-generate: ## Regenerate visual matrix .strudel fixtures and manifest
	@node scripts/visual-matrix.mjs --generate

sidebar-session: ## Launch an isolated Neovim session with the opt-in sidebar enabled
	@sh scripts/sidebar-session.sh

##@ Interactive menus 🧭

wizard: ## Choose an opt-in interactive wizard; WIZARD=<id> launches one directly
	@node scripts/menu.mjs --menu wizards $(if $(WIZARD),--select $(WIZARD)) -- $(ARGS)

real-check: ## Choose an opt-in real-engine check; CHECK=<id> launches one directly
	@node scripts/menu.mjs --menu real-checks $(if $(CHECK),--select $(CHECK)) -- $(ARGS)

# Backward-compatible aliases for documented wizard targets. Hidden from `make
# help`; all descriptions and commands live in scripts/menu.mjs.
visual-matrix: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
sidebar-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
external-io-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
hydra-visual-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mcp-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mcp-context-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mcp-runtime-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
label-eval-manual: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
completion-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
completion-doc-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
full-window-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
slider-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
browser-policy-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
extmarks-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
multi-call-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
chord-audio-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
pianoroll-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
pitchwheel-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
punchcard-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
scope-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
spectrum-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
spectrum-waterfall-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
spiral-parity: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
scaffold-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
scaffold-style-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
scaffold-setup-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
samples-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
effects-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mixer-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mixer-variant-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
mixer-perf-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
source-highlight-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
genre-presets-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)
voices-wizard: ; @node scripts/menu.mjs --menu wizards --select $@ -- $(ARGS)

# Backward-compatible aliases for documented real-engine checks. Hidden from
# `make help`; all commands and STRDL_* opt-in flags live in scripts/menu.mjs.
real-engine-smoke: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-engine-perf: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-engine-controls: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-engine-hydra: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
visual-engine-baseline: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-engine-inline: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-scaffold: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-effects: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-mixer: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-sample-network: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-full-window: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-native-img: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-audio-consent: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-export-wav: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
io-fake-peers: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-pianoroll-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-punchcard-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-scope-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-scope-waveform: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-spectrum-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-spectrum-bars: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-spectrum-waterfall: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-print-bridge: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-websocket-bridge: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-composite-perf: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-spiral-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-pitchwheel-matrix: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-animate-lifecycle: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-gm-fonts: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-genre-presets: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)
real-genre-audio: ; @node scripts/menu.mjs --menu real-checks --select $@ -- $(ARGS)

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

sound-voices-refresh: ## Opt-in: rebuild the offline name-only voice catalogue from the pinned LSP snapshot
	@echo "$(YEL)Building offline sound voice dataset...$(D)"
	@node scripts/build-sound-voices.mjs
	@echo "$(YEL)* $(_SUCCESS) Sound voice data rebuilt$(D)"

gm-voices-refresh: ## Opt-in: rebuild the offline GM voice catalogue from helper GM_FONTS
	@echo "$(YEL)Building offline GM voice dataset...$(D)"
	@node scripts/build-gm-voices.mjs
	@echo "$(YEL)* $(_SUCCESS) GM voice data rebuilt$(D)"

reference-refresh: vendor-strudel ## Opt-in: rebuild the offline editor reference dataset
	@echo "$(YEL)Building offline reference data from Atlas canonical exports...$(D)"
	@node scripts/build-reference.mjs
	@echo "$(YEL)* $(_SUCCESS) Offline reference data rebuilt$(D)"

bootstrap: ## Opt-in install of pinned LSP, parser and helper deps (assumes yes)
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
