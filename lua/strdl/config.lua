--- Configuration schema, validation and migration for strdl.nvim.
--
-- Owns the canonical defaults and the `config_version = 1` contract. The
-- schema is grouped into `filetype`/`extensions`, `parser`, `lsp`, `runtime`
-- (with `engine`, `eval`, `history`, `safety`, `performance`, `audio` and `io`
-- subgroups), `debug`, `visual`, `snippets`, `workspace`, `session`,
-- `reference`, `editor` (including the opt-in `mcp` client), `diagnostics`,
-- `keymaps` and `ui`.
--
-- Resolution order is project config file, then explicit `setup` options, with
-- legacy keys migrated and unknown keys ignored with a notice. The result is
-- merged over a fresh copy of `defaults` and validated; failures are returned
-- as error strings and emitted as error notifications rather than raised. A
-- session-only allowlist (`SETTABLE`) permits selected live edits via `M.set`.
-- Helper envelopes must carry `PROTOCOL_VERSION = 'strdl/1'`.
---@module 'strdl.config'

local M = {}

--- Only accepted version for runtime helper envelopes; others are rejected.
M.PROTOCOL_VERSION = 'strdl/1'

--- Only accepted root `config_version`; other values fail validation.
M.CONFIG_VERSION = 1

--- Narrowest sidebar width that still renders every tab title and method name.
--
-- The tab titles wrap into at most two rows, so they need about 27 columns.
-- A single-column reference entry needs the four-column gutter, a double-width
-- icon, one space and the longest offline method name (29 cells), or 36 cells.
-- The larger constraint wins; narrower widths would clip or wrap entries.
M.MIN_SIDEBAR_WIDTH = 36

--- Canonical default configuration tree.
--
-- Every schema group and subgroup has a value here, so partial user configs
-- remain valid after being merged over a fresh copy. Encoded decisions include
-- a hidden/headless runtime with opt-in audio consent, pinned LSP and parser
-- versions, refresh-only auto-evaluation and bounded evaluation history.
--- Check whether an OSC host is a bare hostname, IPv4 or IPv6 literal.
--
-- Rejects URL syntax (`@`, `/`, `?`, `#`, whitespace, embedded `:port`) so
-- WebSocket URL construction cannot redirect the configured target.
---@param host any Candidate host value.
---@return boolean True when the host is safe for `ws://host:port`.
function M.valid_osc_host(host)
  if type(host) ~= 'string' or host == '' or host:find('[%s@/?#\\]') then
    return false
  end
  if host:match('^[%w%.%-]+$') or host:match('^%[[0-9a-fA-F:%.]+%]$') then
    return true
  end
  local _, colons = host:gsub(':', ':')
  return colons >= 2 and host:match('^[0-9a-fA-F:%.]+$') ~= nil
end

local defaults = {
  config_version = 1,

  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    pin = '3.0.2',
    language = 'strudel',
    scope = 'source.strdl',
    auto_install = false,
  },

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.9.4',
    root_markers = { 'package.json', '.git' },
    settings = {
      strudelLsp = {
        diagnostics = {
          enabled = true,
          -- Curated R-117 / R-144 defaults: keep downgrading these two codes
          -- to hints for runtime-injected names that upstream catalogs may
          -- still omit. Server 1.9.4 resolves setcps (server ADR-188) and S
          -- (server ADR-201); _animate remains editor-owned (server ADR-202).
          severity = {
            ['syntax-error'] = 'warning',
            ['unknown-global'] = 'hint',
            ['unknown-pattern-method'] = 'hint',
            ['empty-group'] = 'warning',
            ['unmatched-close'] = 'warning',
            ['mismatched-close'] = 'warning',
            ['empty-step'] = 'warning',
          },
        },
        inlayHints = { enabled = false },
      },
    },
    completion = { autotrigger = true, identifier_trigger = true, widget_options = true },
    semantic_tokens = true,
    folding = 'treesitter',
  },

  runtime = {
    enable = true,
    provider = 'headless',
    default_session = 'default',
    protocol = 'strdl/1',
    auto_connect = true,
    reconnect = true,
    -- Real evaluations with several widget captures can exceed two seconds.
    timeout_ms = 10000,
    auto_eval = false,
    helper = false,
    adapter = false,
    engine = {
      mode = 'hidden',
      url = false,
      chromium = false,
      launch_args = {},
      cdp_port = 0,
      feed_strudel = false,
      soundfonts = { enable = false, dir = false },
      autoplay_gesture = false,
      headless_browser = true,
    },
    eval = {
      fragment_context = 'definitions',
      autostart = true,
      should_hush = { buffer = true, fragment = false },
      auto_eval_mode = 'refresh_only',
      on_save = true,
      in_flight = 'latest',
      debounce_ms = 250,
    },
    history = { max_entries = 200 },
    safety = {
      require_parse_ok = true,
      max_code_bytes = 65536,
    },
    performance = {
      eval_budget_ms = 16,
      frame_budget_ms = 4,
      track_metrics = true,
    },
    audio = {
      gain = 1.0,
      output_latency_ms = 20,
      max_polyphony = 16,
      multi_channel_orbits = false,
      audio_device_name = false,
      disable_worklets = false,
    },
    io = {
      osc = { enable = false, host = '127.0.0.1', port = 8080 },
      midi = { enable = false },
      export = { dir = '.strdl/export', wav = false, png = false, events = false },
    },
    network = {
      -- Startup-only: seven GitHub sample maps are registered by the hidden
      -- engine by default (ADR-0031); false keeps the runtime fully offline.
      sample_maps = true,
      -- Default-off: opt-in external WebSocket signal source (ADR-0076).
      websocket = false,
    },
  },

  debug = { enable = false, level = 'info', include_code = false },

  visual = {
    -- :StrdlVisual opts in to image-only frames; eval is audio-only by default.
    enable = false,
    inline = { image_backend = 'vim.ui.img' },
    image = { fps = 12, max_frame_bytes = 1048576 },
    slider = { enable = true, mouse = true },
    -- Readability aids for opt-in full-window background visuals (ADR-0080).
    background = { scrim = true, high_contrast = true },
    -- Editor decoration for the currently sounding mini-notation token.
    source_highlight = {
      enable = true,
      highlight = 'StrdlVisualSource',
      max_entries = 256,
      fps = 30,
      -- Announce arrange() sections: 'both', 'float', 'notify' or 'off'.
      -- Legacy 'virt_text' is accepted as an alias for 'float' (ADR-0088).
      arrange_announce = 'both',
    },
  },

  snippets = {
    dirs = {},
    builtin = true,
    trust_external = 'warn',
  },

  workspace = {
    config_file = '.strdl/config.json',
    sample_root = 'samples',
    store_state = true,
    -- false resolves STRUDEL_VAULT_PATH, then ~/C0D3/STRUDEL/strudel.vault.
    vault_dir = false,
  },

  session = { persist = false },

  reference = {
    sidebar = {
      enable = true, auto_open = true, width = 54, follow_cursor = true,
      default_section = 'reference', icons = true, relative_numbers = true,
    },
  },

  -- Opt-in global mixer over upstream Strudel buses (ADR-0094).
  effects = {
    mixer = {
      enable = false,
      preset = 'studio',
      file = '.strdl/mixer.json',
    },
  },

  editor = {
    enable = false,
    providers = {
      lsp = true, treesitter = true, inspector = false, formatter = false,
      reference = false,
    },
    runtime_visual = true,
    navigation = false,
    documentation = false,
    semantic_highlights = false,
    panels = false,
    mcp = {
      enable = false,
      command = false,
      timeout_ms = 5000,
      context = {
        enable = false,
        path = false,
        throttle_ms = 250,
        max_excerpt_bytes = 16384,
      },
      -- ADR-0083: opt-in muted runtime evaluation for strudel-mcp.
      runtime_eval = {
        enable = false,
        endpoint = false,
        grant_ttl_ms = 60000,
        max_events = 200,
        max_ms = 2000,
      },
    },
  },

  diagnostics = {
    update_in_insert = false,
    virtual_text = 'current_line',
    signs = true,
  },
  keymaps = { enable = true, textobjects = false },
  ui = {
    statusline = true,
    eval_marks = true,
    eval_mark_ttl_ms = 1500,
    logs = 'quickfix',
  },
}

--- Module-local state shared by the setup and accessors.
--
-- `current` is nil until a successful setup; `last_errors` and `notices` are
-- reset at the start of every `setup_sources` call and read through
-- `M.errors()` and `publish_notices()` respectively.
local current = nil
local last_errors = {}
local notices = {}

--- Recursively copy a value.
--
-- Tables are deep-copied into a new table; all other values are returned as-is.
-- Used to keep caller inputs and the module defaults immutable across setup.
---@param value any The value to copy.
---@return any A deep copy for tables, otherwise the value itself.
---@private
local function copy(value)
  if type(value) ~= 'table' then
    return value
  end
  local out = {}
  for k, v in pairs(value) do
    out[k] = copy(v)
  end
  return out
end

--- Report whether a table is a sequence (array-like).
--
-- True for an empty table or a table whose keys are all numeric and contiguous
-- from 1 to `#value`; any non-numeric key makes it false. Used to distinguish
-- lists from configuration sub-tables during merge and validation.
---@param value any Candidate value.
---@return boolean True when `value` is a sequence.
---@private
local function is_array(value)
  if type(value) ~= 'table' then
    return false
  end
  local count = 0
  for key in pairs(value) do
    if type(key) ~= 'number' then
      return false
    end
    count = count + 1
  end
  return count == 0 or count == #value
end

--- Render a dotted-path key list as a string.
---@param path string[] Ordered path components.
---@return string Dot-joined path, used in migration and warning messages.
---@private
local function path_to_string(path)
  return table.concat(path, '.')
end

--- Read a value at a dotted path from a nested table.
--
-- Returns nil as soon as an intermediate node is not a table or a key is
-- absent, so callers can treat missing and invalid paths identically.
---@param root table The table to read from.
---@param path string[] Ordered path components.
---@return any The value at `path`, or nil when absent.
---@private
local function get_path(root, path)
  local node = root
  for _, key in ipairs(path) do
    if type(node) ~= 'table' then
      return nil
    end
    node = node[key]
  end
  return node
end

--- Write a value at a dotted path, creating intermediate tables.
--
-- Missing intermediate nodes are created as empty tables before the final
-- component is assigned.
---@param root table The table to mutate.
---@param path string[] Ordered path components.
---@param value any Value to assign at the final component.
---@note Mutates `root` in place.
---@private
---@return nil Nothing; the function acts through side effects.
local function set_path(root, path, value)
  local node = root
  for i = 1, #path - 1 do
    local key = path[i]
    if type(node[key]) ~= 'table' then
      node[key] = {}
    end
    node = node[key]
  end
  node[path[#path]] = value
end

--- Remove a value at a dotted path.
--
-- Stops silently when an intermediate node is absent or not a table. Used by
-- `migrate` to drop legacy keys after copying their values to new paths.
---@param root table The table to mutate.
---@param path string[] Ordered path components.
---@note Mutates `root` in place on success; returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
local function del_path(root, path)
  local node = root
  for i = 1, #path - 1 do
    node = node and node[path[i]]
    if type(node) ~= 'table' then
      return
    end
  end
  if type(node) == 'table' then
    node[path[#path]] = nil
  end
end

--- Queue a non-modal migration or warning notice.
--
-- Appends to module-local `notices` for later delivery by `publish_notices`.
-- Defaults to `vim.log.levels.WARN` when no level is supplied.
---@param message string Notice text.
---@param level number|nil Vim log level; defaults to WARN.
---@note Mutates module-local `notices`; does not call `vim.notify` directly.
---@private
---@return nil Nothing; the function acts through side effects.
local function note(message, level)
  notices[#notices + 1] = { message = message, level = level or vim.log.levels.WARN }
end

--- Rewrite legacy configuration keys in place.
--
-- Rejects `runtime.engine.autoplay_gesture = true` as a validation error and
-- removes it; maps renamed keys such as `native_view` to visual native style,
-- `visual.image.target` to `visual.layout` and `parser.name` to
-- `parser.language`; converts legacy `parser.install` and `parser.filetypes`;
-- and drops the bare `gr` reference mapping in favour of `grr`. Each change is
-- recorded as a queued notice.
---@param user table Mutable user config tree, already overlaid with options.
---@note Mutates `user`, module-local `last_errors` and `notices`.
---@see strdl.config.setup_sources
---@private
---@return nil Nothing; the function acts through side effects.
local function migrate(user)
  if get_path(user, { 'runtime', 'engine', 'autoplay_gesture' }) == true then
    del_path(user, { 'runtime', 'engine', 'autoplay_gesture' })
    last_errors[#last_errors + 1] = 'runtime.engine.autoplay_gesture = true is rejected; use false or "prompt" plus an explicit per-session grant'
  end

  local mappings = {
    { { 'native_view' }, { 'visual', 'native', 'style' } },
    { { 'visual', 'native_view' }, { 'visual', 'native', 'style' } },
    { { 'visual', 'image', 'target' }, { 'visual', 'layout' } },
    { { 'visual', 'targets' }, { 'visual', 'sources' } },
    { { 'runtime', 'auto_eval_debounce_ms' }, { 'runtime', 'eval', 'debounce_ms' } },
    { { 'runtime', 'eval', 'max_entries' }, { 'runtime', 'history', 'max_entries' } },
    { { 'runtime', 'eval', 'history', 'max_entries' }, { 'runtime', 'history', 'max_entries' } },
    { { 'parser', 'name' }, { 'parser', 'language' } },
  }

  local legacy_install = get_path(user, { 'parser', 'install' })
  if legacy_install ~= nil then
    set_path(user, { 'parser', 'auto_install' }, legacy_install == 'auto')
    del_path(user, { 'parser', 'install' })
    note('Migrated legacy parser.install to parser.auto_install', vim.log.levels.WARN)
  end

  local legacy_parser_filetypes = get_path(user, { 'parser', 'filetypes' })
  if legacy_parser_filetypes ~= nil then
    set_path(user, { 'extensions' }, legacy_parser_filetypes)
    del_path(user, { 'parser', 'filetypes' })
    note('Migrated legacy parser.filetypes to extensions', vim.log.levels.WARN)
  end

  for _, mapping in ipairs(mappings) do
    local from, to = mapping[1], mapping[2]
    local value = get_path(user, from)
    if value ~= nil then
      set_path(user, to, value)
      del_path(user, from)
      note(
        'Migrated legacy config key ' .. path_to_string(from) .. ' to ' .. path_to_string(to),
        vim.log.levels.WARN
      )
    end
  end

  local references = get_path(user, { 'keymaps', 'references' })
  if references == 'gr' then
    del_path(user, { 'keymaps', 'references' })
    note('Ignored legacy bare "gr" reference mapping; Neovim 0.11 uses "grr"', vim.log.levels.WARN)
  end
end

--- Recursively merge user values into a template, recording unknown keys.
--
-- For non-array table values that also have a table default, recurses so
-- partial sub-tables are preserved; other values are copied wholesale into the
-- template. Keys absent from the template are ignored and appended to
-- `warnings` as dotted paths.
---@param user table Source user config subtree.
---@param template table Destination subtree, mutated in place.
---@param path string[] Path components of the current subtree, for messages.
---@param warnings string[] Accumulator for unknown-key warnings.
---@note Mutates `template` and `warnings`.
---@private
---@return nil Nothing; the function acts through side effects.
local function merge(user, template, path, warnings)
  for key, value in pairs(user) do
    local child_path = {}
    for _, part in ipairs(path) do
      child_path[#child_path + 1] = part
    end
    child_path[#child_path + 1] = key

    local default_value = template[key]
    if default_value == nil then
      warnings[#warnings + 1] = 'Ignored unknown config key ' .. path_to_string(child_path)
    elseif type(value) == 'table' and type(default_value) == 'table' and not is_array(default_value) then
      merge(value, default_value, child_path, warnings)
    else
      template[key] = copy(value)
    end
  end
end

--- Overlay source values onto a target recursively.
--
-- Merges nested non-array tables so explicit options override project config
-- key by key; arrays and scalar values replace the target value wholesale.
-- Used to apply `opts` on top of the project config before migration.
---@param target table Destination tree, mutated in place.
---@param source table Overlay tree, left unchanged.
---@note Mutates `target`.
---@private
---@return nil Nothing; the function acts through side effects.
local function deep_override(target, source)
  for key, value in pairs(source) do
    local existing = target[key]
    if type(value) == 'table' and type(existing) == 'table'
      and not is_array(value) and not is_array(existing) then
      deep_override(existing, value)
    else
      target[key] = copy(value)
    end
  end
end

--- Report whether a value belongs to an allowed set.
--
-- A nil value passes, so optional keys can share the same validator.
---@param value any Candidate value.
---@param allowed any[] List of accepted values.
---@return boolean True when `value` is nil or matches an allowed entry.
---@private
local function one_of(value, allowed)
  if value == nil then
    return true
  end
  for _, candidate in ipairs(allowed) do
    if value == candidate then
      return true
    end
  end
  return false
end

--- Report whether a value is a strictly positive number.
---@param value any Candidate value.
---@return boolean True for numbers greater than zero.
---@private
local function positive_number(value)
  return type(value) == 'number' and value > 0
end

--- Report whether a value is a non-empty list of strings.
---@param value any Candidate value.
---@return boolean True for a non-empty array whose entries are all strings.
---@private
local function string_list(value)
  if type(value) ~= 'table' or #value == 0 then
    return false
  end
  for _, item in ipairs(value) do
    if type(item) ~= 'string' then
      return false
    end
  end
  return true
end

--- Report whether a value is a list of strings, possibly empty.
---@param value any Candidate value.
---@return boolean True for an array whose entries are all strings.
---@private
local function string_array(value)
  if type(value) ~= 'table' then
    return false
  end
  for _, item in ipairs(value) do
    if type(item) ~= 'string' then
      return false
    end
  end
  return true
end

--- Report whether a value is a table or the literal `false`.
---@param value any Candidate value.
---@return boolean True for tables and `false`.
---@private
local function optional_table_or_false(value)
  return value == false or type(value) == 'table'
end

--- Report whether a value is a string or the literal `false`.
---@param value any Candidate value.
---@return boolean True for strings and `false`.
---@private
local function optional_string_or_false(value)
  return value == false or type(value) == 'string'
end

--- Validate the literal loopback endpoint grammar for muted runtime eval.
---@param value any Candidate endpoint.
---@return boolean True for `127.0.0.1:<1..65535>` without leading zeros.
---@private
local function valid_runtime_endpoint(value)
  if type(value) ~= 'string' then
    return false
  end
  local port = value:match('^127%.0%.0%.1:([1-9]%d*)$')
  return port ~= nil and tonumber(port) <= 65535
end

--- Report whether a value is a number greater than or equal to zero.
---@param value any Candidate value.
---@return boolean True for non-negative numbers.
---@private
local function nonnegative_number(value)
  return type(value) == 'number' and value >= 0
end

-- Chromium flags that would expose CDP or weaken process isolation (R-126).
local FORBIDDEN_LAUNCH_FLAGS = {
  ['--remote-allow-origins'] = true,
  ['--no-sandbox'] = true,
  ['--disable-web-security'] = true,
  ['--disable-site-isolation-trials'] = true,
  ['--user-data-dir'] = true,
  ['--headless'] = true,
  ['--headless=new'] = true,
  ['--headless=old'] = true,
}

--- Report whether a URL uses an http loopback host with no credentials.
---@param url string|false Candidate URL.
---@return boolean True for false or an http://127.0.0.1 / http://localhost URL.
---@private
local function loopback_url(url)
  if url == false then return true end
  local scheme, rest = url:match('^(https?)://(.*)$')
  if scheme ~= 'http' or not rest then return false end
  local authority = rest:match('^([^/?#]+)')
  if not authority or authority:find('@', 1, true) then return false end
  local host, port = authority:match('^([^:]+):(%d+)$')
  if not host then host = authority end
  if host ~= '127.0.0.1' and host ~= 'localhost' then return false end
  if port then
    local number = tonumber(port)
    if not number or number < 1 or number > 65535 then return false end
  end
  local tail = rest:sub(#authority + 1)
  return tail == '' or tail:sub(1, 1) == '/'
end

--- Report whether Chromium launch arguments obey the launch policy.
---@param args string[] Launch argument array.
---@return boolean True when no forbidden flag is present.
---@private
local function safe_launch_args(args)
  for _, arg in ipairs(args) do
    local flag = arg:match('^([^=]+)')
    if flag and (flag:find('^%-%-remote%-debugging%-', 1, false)
      or FORBIDDEN_LAUNCH_FLAGS[flag]) then
      return false
    end
  end
  return true
end

--- Validate a fully merged configuration tree.
--
-- Appends one error string per violated rule to module-local `last_errors`
-- instead of raising. Covers the pinned LSP and parser values, enable flags,
-- enum choices and numeric bounds, hidden/headless engine mode, autoplay
-- consent, bounded history, sidebar limits, evaluation safety and I/O settings,
-- the opt-in editor MCP client, and the debug level. Callers inspect
-- `M.errors()` after the call.
---@param cfg table Fully merged configuration to validate.
---@note Mutates `last_errors`; returns nothing.
---@see strdl.config.errors
---@private
---@return nil Nothing; the function acts through side effects.
local function validate(cfg)
  local runtime = cfg.runtime

  if type(cfg.lsp.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.enable must be a boolean'
  end
  if not string_list(cfg.lsp.cmd) then
    last_errors[#last_errors + 1] = 'lsp.cmd must be a non-empty string list'
  end
  if cfg.lsp.pin ~= '1.9.4' then
    last_errors[#last_errors + 1] = 'lsp.pin must be 1.9.4'
  end
  if not string_list(cfg.lsp.root_markers) then
    last_errors[#last_errors + 1] = 'lsp.root_markers must be a non-empty string list'
  end
  if type(cfg.lsp.completion.autotrigger) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.completion.autotrigger must be a boolean'
  end
  if type(cfg.lsp.completion.identifier_trigger) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.completion.identifier_trigger must be a boolean'
  end
  if type(cfg.lsp.completion.widget_options) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.completion.widget_options must be a boolean'
  end
  if type(cfg.lsp.semantic_tokens) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.semantic_tokens must be a boolean'
  end
  if not one_of(cfg.lsp.folding, { 'treesitter', 'lsp' }) then
    last_errors[#last_errors + 1] = 'lsp.folding must be treesitter or lsp'
  end
  if type(cfg.effects) ~= 'table' or type(cfg.effects.mixer) ~= 'table' then
    last_errors[#last_errors + 1] = 'effects.mixer must be a table'
  else
    local mixer = cfg.effects.mixer
    if type(mixer.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'effects.mixer.enable must be a boolean'
    end
    if type(mixer.preset) ~= 'string' or mixer.preset == '' then
      last_errors[#last_errors + 1] = 'effects.mixer.preset must be a non-empty string'
    end
    if type(mixer.file) ~= 'string' or mixer.file == '' then
      last_errors[#last_errors + 1] = 'effects.mixer.file must be a non-empty string'
    end
  end
  if type(cfg.editor.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'editor.enable must be a boolean'
  end
  for _, name in ipairs({ 'lsp', 'treesitter', 'inspector', 'formatter', 'reference' }) do
    if type(cfg.editor.providers[name]) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'editor.providers.' .. name .. ' must be a boolean'
    end
  end
  for _, name in ipairs({ 'runtime_visual', 'navigation', 'documentation', 'semantic_highlights', 'panels' }) do
    if type(cfg.editor[name]) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'editor.' .. name .. ' must be a boolean'
    end
  end
  if type(cfg.editor.mcp) ~= 'table' then
    last_errors[#last_errors + 1] = 'editor.mcp must be a table'
  else
    local mcp = cfg.editor.mcp
    if type(mcp.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'editor.mcp.enable must be a boolean'
    end
    if not optional_string_or_false(mcp.command) then
      last_errors[#last_errors + 1] = 'editor.mcp.command must be false or a string'
    elseif type(mcp.command) == 'string' and mcp.command == '' then
      last_errors[#last_errors + 1] = 'editor.mcp.command must not be empty'
    elseif mcp.enable == true and mcp.command == false then
      last_errors[#last_errors + 1] = 'editor.mcp.command is required when editor.mcp.enable is true'
    end
    if not positive_number(mcp.timeout_ms) then
      last_errors[#last_errors + 1] = 'editor.mcp.timeout_ms must be positive'
    end
    if type(mcp.context) ~= 'table' then
      last_errors[#last_errors + 1] = 'editor.mcp.context must be a table'
    else
      local context = mcp.context
      if type(context.enable) ~= 'boolean' then
        last_errors[#last_errors + 1] = 'editor.mcp.context.enable must be a boolean'
      end
      if not optional_string_or_false(context.path) then
        last_errors[#last_errors + 1] = 'editor.mcp.context.path must be false or a string'
      elseif type(context.path) == 'string' and context.path == '' then
        last_errors[#last_errors + 1] = 'editor.mcp.context.path must not be empty'
      end
      if not positive_number(context.throttle_ms) then
        last_errors[#last_errors + 1] = 'editor.mcp.context.throttle_ms must be positive'
      end
      if not positive_number(context.max_excerpt_bytes)
        or context.max_excerpt_bytes > 16384 then
        last_errors[#last_errors + 1] = 'editor.mcp.context.max_excerpt_bytes must be 1..16384'
      end
    end
    if type(mcp.runtime_eval) ~= 'table' then
      last_errors[#last_errors + 1] = 'editor.mcp.runtime_eval must be a table'
    else
      local runtime_eval = mcp.runtime_eval
      if type(runtime_eval.enable) ~= 'boolean' then
        last_errors[#last_errors + 1] = 'editor.mcp.runtime_eval.enable must be a boolean'
      end
      if not optional_string_or_false(runtime_eval.endpoint) then
        last_errors[#last_errors + 1] =
          'editor.mcp.runtime_eval.endpoint must be false or a string'
      elseif type(runtime_eval.endpoint) == 'string'
        and not valid_runtime_endpoint(runtime_eval.endpoint) then
        last_errors[#last_errors + 1] =
          'editor.mcp.runtime_eval.endpoint must be 127.0.0.1:<port>'
      end
      if not positive_number(runtime_eval.grant_ttl_ms)
        or runtime_eval.grant_ttl_ms > 60000 then
        last_errors[#last_errors + 1] =
          'editor.mcp.runtime_eval.grant_ttl_ms must be 1..60000'
      end
      if not positive_number(runtime_eval.max_events)
        or runtime_eval.max_events > 200 then
        last_errors[#last_errors + 1] =
          'editor.mcp.runtime_eval.max_events must be 1..200'
      end
      if not positive_number(runtime_eval.max_ms) or runtime_eval.max_ms > 5000 then
        last_errors[#last_errors + 1] = 'editor.mcp.runtime_eval.max_ms must be 1..5000'
      end
    end
  end
  if type(cfg.reference) ~= 'table' or type(cfg.reference.sidebar) ~= 'table' then
    last_errors[#last_errors + 1] = 'reference.sidebar must be a table'
  else
    if type(cfg.reference.sidebar.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.enable must be a boolean'
    end
    if cfg.reference.sidebar.auto_open ~= nil
      and type(cfg.reference.sidebar.auto_open) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.auto_open must be a boolean'
    end
    if not positive_number(cfg.reference.sidebar.width)
      or cfg.reference.sidebar.width < M.MIN_SIDEBAR_WIDTH or cfg.reference.sidebar.width > 100 then
      last_errors[#last_errors + 1] = 'reference.sidebar.width must be between '
        .. M.MIN_SIDEBAR_WIDTH .. ' and 100'
    end
    if type(cfg.reference.sidebar.follow_cursor) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.follow_cursor must be a boolean'
    end
    if type(cfg.reference.sidebar.icons) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.icons must be a boolean'
    end
    if type(cfg.reference.sidebar.relative_numbers) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.relative_numbers must be a boolean'
    end
    local sections = { patterns = true, sounds = true, reference = true, console = true, settings = true, export = true }
    if type(cfg.reference.sidebar.default_section) ~= 'string'
      or not sections[cfg.reference.sidebar.default_section] then
      last_errors[#last_errors + 1] = 'reference.sidebar.default_section must name a sidebar section'
    end
  end
  if type(cfg.diagnostics.update_in_insert) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'diagnostics.update_in_insert must be a boolean'
  end
  if not one_of(cfg.diagnostics.virtual_text, { false, true, 'current_line' }) then
    last_errors[#last_errors + 1] = 'diagnostics.virtual_text must be false, true, or "current_line"'
  end
  if type(cfg.diagnostics.signs) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'diagnostics.signs must be a boolean'
  end
  if type(cfg.keymaps.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'keymaps.enable must be a boolean'
  end
  if type(cfg.keymaps.textobjects) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'keymaps.textobjects must be a boolean'
  end
  if type(cfg.ui.statusline) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'ui.statusline must be a boolean'
  end
  if type(cfg.ui.eval_marks) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'ui.eval_marks must be a boolean'
  end
  if not positive_number(cfg.ui.eval_mark_ttl_ms) then
    last_errors[#last_errors + 1] = 'ui.eval_mark_ttl_ms must be positive'
  end
  if not one_of(cfg.ui.logs, { 'quickfix', 'scratch' }) then
    last_errors[#last_errors + 1] = 'ui.logs must be quickfix or scratch'
  end

  if type(runtime.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.enable must be a boolean'
  end
  if not one_of(runtime.provider, { 'headless', 'custom', 'noop' }) then
    last_errors[#last_errors + 1] = 'runtime.provider must be headless, custom, or noop'
  end
  if type(runtime.default_session) ~= 'string' or runtime.default_session == '' then
    last_errors[#last_errors + 1] = 'runtime.default_session must be a non-empty string'
  end
  if runtime.protocol ~= M.PROTOCOL_VERSION then
    last_errors[#last_errors + 1] = 'runtime.protocol must be strdl/1'
  end
  if type(runtime.auto_connect) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.auto_connect must be a boolean'
  end
  if type(runtime.reconnect) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.reconnect must be a boolean'
  end
  if type(runtime.auto_eval) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.auto_eval must be a boolean'
  end
  if not positive_number(runtime.timeout_ms) then
    last_errors[#last_errors + 1] = 'runtime.timeout_ms must be positive'
  end
  if not optional_table_or_false(runtime.helper) then
    last_errors[#last_errors + 1] = 'runtime.helper must be false or a table'
  end
  if not optional_table_or_false(runtime.adapter) then
    last_errors[#last_errors + 1] = 'runtime.adapter must be false or a table'
  end
  if not one_of(runtime.engine.mode, { 'hidden' }) then
    last_errors[#last_errors + 1] = 'runtime.engine.mode must be hidden'
  end
  if not optional_string_or_false(runtime.engine.url) then
    last_errors[#last_errors + 1] = 'runtime.engine.url must be false or a string'
  elseif type(runtime.engine.url) == 'string'
    and not loopback_url(runtime.engine.url) then
    last_errors[#last_errors + 1] =
      'runtime.engine.url must be an http://127.0.0.1 or http://localhost loopback URL (R-126)'
  end
  if not optional_string_or_false(runtime.engine.chromium) then
    last_errors[#last_errors + 1] = 'runtime.engine.chromium must be false or a string'
  elseif type(runtime.engine.chromium) == 'string' and runtime.engine.chromium == '' then
    last_errors[#last_errors + 1] = 'runtime.engine.chromium must not be empty'
  end
  if not string_array(runtime.engine.launch_args) then
    last_errors[#last_errors + 1] = 'runtime.engine.launch_args must be a string list'
  elseif not safe_launch_args(runtime.engine.launch_args) then
    last_errors[#last_errors + 1] =
      'runtime.engine.launch_args contains a CDP or isolation-weakening flag (R-126)'
  end
  if not nonnegative_number(runtime.engine.cdp_port) then
    last_errors[#last_errors + 1] = 'runtime.engine.cdp_port must be non-negative'
  elseif runtime.engine.cdp_port ~= 0 then
    last_errors[#last_errors + 1] =
      'runtime.engine.cdp_port is inert; no CDP TCP port is opened (ADR-0008, R-126)'
  end
  if type(runtime.engine.feed_strudel) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.engine.feed_strudel must be a boolean'
  end
  if type(runtime.engine.soundfonts) ~= 'table' then
    last_errors[#last_errors + 1] = 'runtime.engine.soundfonts must be a table'
  else
    if type(runtime.engine.soundfonts.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'runtime.engine.soundfonts.enable must be a boolean'
    end
    if not optional_string_or_false(runtime.engine.soundfonts.dir) then
      last_errors[#last_errors + 1] = 'runtime.engine.soundfonts.dir must be false or a string'
    elseif type(runtime.engine.soundfonts.dir) == 'string'
      and runtime.engine.soundfonts.dir == '' then
      last_errors[#last_errors + 1] = 'runtime.engine.soundfonts.dir must not be empty'
    end
    if runtime.engine.soundfonts.enable == true
      and type(runtime.engine.soundfonts.dir) ~= 'string' then
      last_errors[#last_errors + 1] =
        'runtime.engine.soundfonts.dir is required when soundfonts.enable is true (R-130)'
    end
  end
  if type(runtime.safety.require_parse_ok) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.safety.require_parse_ok must be a boolean'
  end
  if not positive_number(runtime.safety.max_code_bytes) then
    last_errors[#last_errors + 1] = 'runtime.safety.max_code_bytes must be positive'
  end
  if runtime.engine.autoplay_gesture ~= false and runtime.engine.autoplay_gesture ~= 'prompt' then
    last_errors[#last_errors + 1] = 'runtime.engine.autoplay_gesture must be false or "prompt"'
  end
  if not one_of(runtime.eval.fragment_context, { 'none', 'definitions', 'full' }) then
    last_errors[#last_errors + 1] = 'runtime.eval.fragment_context must be none, definitions, or full'
  end
  if type(runtime.eval.autostart) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.eval.autostart must be a boolean'
  end
  if type(runtime.eval.should_hush.buffer) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.eval.should_hush.buffer must be a boolean'
  end
  if type(runtime.eval.should_hush.fragment) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.eval.should_hush.fragment must be a boolean'
  end
  if not one_of(runtime.eval.auto_eval_mode, { 'refresh_only', 'autostart' }) then
    last_errors[#last_errors + 1] = 'runtime.eval.auto_eval_mode must be refresh_only or autostart'
  end
  if type(runtime.eval.on_save) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.eval.on_save must be a boolean'
  end
  if runtime.eval.in_flight ~= 'latest' then
    last_errors[#last_errors + 1] = 'runtime.eval.in_flight must be latest'
  end
  if not positive_number(runtime.eval.debounce_ms) then
    last_errors[#last_errors + 1] = 'runtime.eval.debounce_ms must be positive'
  end
  if not positive_number(runtime.history.max_entries) then
    last_errors[#last_errors + 1] = 'runtime.history.max_entries must be positive'
  end
  if not positive_number(runtime.performance.eval_budget_ms) then
    last_errors[#last_errors + 1] = 'runtime.performance.eval_budget_ms must be positive'
  end
  if not positive_number(runtime.performance.frame_budget_ms) then
    last_errors[#last_errors + 1] = 'runtime.performance.frame_budget_ms must be positive'
  end
  if type(runtime.audio.max_polyphony) ~= 'number'
    or runtime.audio.max_polyphony < 1 or runtime.audio.max_polyphony % 1 ~= 0 then
    last_errors[#last_errors + 1] = 'runtime.audio.max_polyphony must be a positive integer'
  end
  if type(runtime.audio.multi_channel_orbits) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.audio.multi_channel_orbits must be a boolean'
  end
  if not optional_string_or_false(runtime.audio.audio_device_name) then
    last_errors[#last_errors + 1] = 'runtime.audio.audio_device_name must be false or a string'
  elseif type(runtime.audio.audio_device_name) == 'string' and runtime.audio.audio_device_name == '' then
    last_errors[#last_errors + 1] = 'runtime.audio.audio_device_name must not be empty'
  end
  if type(runtime.audio.disable_worklets) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.audio.disable_worklets must be a boolean'
  end
  if type(runtime.io.osc.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.io.osc.enable must be a boolean'
  end
  if not M.valid_osc_host(runtime.io.osc.host) then
    last_errors[#last_errors + 1]
      = 'runtime.io.osc.host must be a bare hostname or IP address'
  end
  if type(runtime.io.osc.port) ~= 'number'
    or runtime.io.osc.port < 1 or runtime.io.osc.port > 65535
    or runtime.io.osc.port % 1 ~= 0 then
    last_errors[#last_errors + 1] = 'runtime.io.osc.port must be an integer between 1 and 65535'
  end
  if type(runtime.io.midi.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.io.midi.enable must be a boolean'
  end
  if type(runtime.io.export.dir) ~= 'string' or runtime.io.export.dir == '' then
    last_errors[#last_errors + 1] = 'runtime.io.export.dir must be a non-empty string'
  end
  for _, kind in ipairs({ 'wav', 'png', 'events' }) do
    if type(runtime.io.export[kind]) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'runtime.io.export.' .. kind .. ' must be a boolean'
    end
  end
  if type(runtime.network.sample_maps) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.network.sample_maps must be a boolean'
  end
  if type(runtime.network.websocket) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'runtime.network.websocket must be a boolean'
  end

  if cfg.parser.abi ~= 15 then
    last_errors[#last_errors + 1] = 'parser.abi must be 15'
  end
  if cfg.parser.pin ~= '3.0.2' then
    last_errors[#last_errors + 1] = 'parser.pin must be 3.0.2'
  end
  if type(cfg.parser.auto_install) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'parser.auto_install must be a boolean'
  end

  if type(cfg.visual.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'visual.enable must be a boolean'
  end
  if type(cfg.visual.inline) ~= 'table' then
    last_errors[#last_errors + 1] = 'visual.inline must be a table'
  elseif not one_of(cfg.visual.inline.image_backend, { false, 'vim.ui.img' }) then
    last_errors[#last_errors + 1] = 'visual.inline.image_backend must be false or "vim.ui.img"'
  end
  if type(cfg.visual.image) ~= 'table' then
    last_errors[#last_errors + 1] = 'visual.image must be a table'
  else
    if not positive_number(cfg.visual.image.fps) then
      last_errors[#last_errors + 1] = 'visual.image.fps must be positive'
    end
    if not positive_number(cfg.visual.image.max_frame_bytes) then
      last_errors[#last_errors + 1] = 'visual.image.max_frame_bytes must be positive'
    end
  end
  if type(cfg.visual.slider) ~= 'table' then
    last_errors[#last_errors + 1] = 'visual.slider must be a table'
  elseif type(cfg.visual.slider.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'visual.slider.enable must be a boolean'
  elseif type(cfg.visual.slider.mouse) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'visual.slider.mouse must be a boolean'
  end
  if type(cfg.visual.background) ~= 'table' then
    last_errors[#last_errors + 1] = 'visual.background must be a table'
  else
    if type(cfg.visual.background.scrim) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'visual.background.scrim must be a boolean'
    end
    if type(cfg.visual.background.high_contrast) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'visual.background.high_contrast must be a boolean'
    end
  end

  if type(cfg.visual.source_highlight) ~= 'table' then
    last_errors[#last_errors + 1] = 'visual.source_highlight must be a table'
  else
    if type(cfg.visual.source_highlight.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'visual.source_highlight.enable must be a boolean'
    end
    if type(cfg.visual.source_highlight.highlight) ~= 'string'
      or cfg.visual.source_highlight.highlight == '' then
      last_errors[#last_errors + 1] = 'visual.source_highlight.highlight must be a non-empty string'
    end
    if not positive_number(cfg.visual.source_highlight.max_entries) then
      last_errors[#last_errors + 1] = 'visual.source_highlight.max_entries must be positive'
    end
    if not positive_number(cfg.visual.source_highlight.fps) then
      last_errors[#last_errors + 1] = 'visual.source_highlight.fps must be positive'
    end
    if not one_of(cfg.visual.source_highlight.arrange_announce,
      { 'both', 'float', 'notify', 'off', 'virt_text' }) then
      last_errors[#last_errors + 1] =
        'visual.source_highlight.arrange_announce must be both, float, notify, off or virt_text'
    end
  end

  if type(cfg.snippets.builtin) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'snippets.builtin must be a boolean'
  end
  if not one_of(cfg.snippets.trust_external, { 'warn', 'allow', 'deny' }) then
    last_errors[#last_errors + 1] = 'snippets.trust_external must be warn, allow, or deny'
  end
  if not is_array(cfg.snippets.dirs) then
    last_errors[#last_errors + 1] = 'snippets.dirs must be a list of paths'
  else
    for _, path in ipairs(cfg.snippets.dirs) do
      if type(path) ~= 'string' or path == '' then
        last_errors[#last_errors + 1] = 'snippets.dirs entries must be non-empty strings'
        break
      end
    end
  end
  if type(cfg.workspace.config_file) ~= 'string' or cfg.workspace.config_file == '' then
    last_errors[#last_errors + 1] = 'workspace.config_file must be a non-empty string'
  end
  if type(cfg.workspace.sample_root) ~= 'string' or cfg.workspace.sample_root == '' then
    last_errors[#last_errors + 1] = 'workspace.sample_root must be a non-empty string'
  end
  if type(cfg.workspace.store_state) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'workspace.store_state must be a boolean'
  end
  if not optional_string_or_false(cfg.workspace.vault_dir) then
    last_errors[#last_errors + 1] = 'workspace.vault_dir must be false or a string'
  elseif type(cfg.workspace.vault_dir) == 'string'
    and cfg.workspace.vault_dir == '' then
    last_errors[#last_errors + 1] = 'workspace.vault_dir must not be empty'
  end
  if not one_of(cfg.debug.level, { 'debug', 'info', 'warn', 'error' }) then
    last_errors[#last_errors + 1] = 'debug.level must be debug, info, warn, or error'
  end
end

--- Emit all queued notices as non-modal notifications and clear the queue.
---@note Calls `vim.notify` with title `'strdl.nvim'`; resets module-local `notices`.
---@private
---@return nil Nothing; the function acts through side effects.
local function publish_notices()
  for _, entry in ipairs(notices) do
    vim.notify(entry.message, entry.level, { title = 'strdl.nvim' })
  end
  notices = {}
end

--- Resolve the effective configuration from explicit and project sources.
--
-- Copies both inputs, resets module state, selects `config_version` (opts wins
-- over project; omission defaults to 1 with a notice, any other value is an
-- error), overlays `opts` on `project`, migrates legacy keys, merges the result
-- over fresh defaults while warning about unknown keys, and validates. On
-- validation failure it publishes notices, emits each error as an error
-- notification and returns `false` with the error list; no config is installed.
-- On success it publishes notices, installs the config and returns it. Neither
-- input table is mutated.
---@param opts table|nil Explicit `setup()` options; highest precedence.
---@param project table|nil Project-file config; migrated before merging.
---@return boolean Whether validation succeeded.
---@return table Config table on success, or a list of error strings on failure.
---@see strdl.config.defaults
---@see strdl.config.validate
function M.setup_sources(opts, project)
  opts = type(opts) == 'table' and copy(opts) or {}
  project = type(project) == 'table' and copy(project) or {}
  current = nil
  last_errors = {}
  notices = {}

  local version = opts.config_version
  if version == nil then
    version = project.config_version
  end
  if version == nil then
    note('config_version omitted; defaulting to 1', vim.log.levels.WARN)
    version = 1
  elseif version ~= M.CONFIG_VERSION then
    last_errors[#last_errors + 1] = 'Unsupported config_version ' .. tostring(version) .. '; expected 1'
  end

  local user = project
  user.config_version = nil
  deep_override(user, opts)
  migrate(user)

  local warnings = {}
  local cfg = copy(defaults)
  merge(user, cfg, {}, warnings)
  for _, warning in ipairs(warnings) do
    note(warning, vim.log.levels.WARN)
  end

  validate(cfg)

  if #last_errors > 0 then
    publish_notices()
    for _, err in ipairs(last_errors) do
      vim.notify(err, vim.log.levels.ERROR, { title = 'strdl.nvim config' })
    end
    return false, last_errors
  end

  current = cfg
  publish_notices()
  return true, cfg
end

--- Set up the configuration from explicit options with no project config.
---@param opts table|nil Explicit setup options.
---@return boolean Whether validation succeeded.
---@return table Config table on success, or error strings on failure.
---@see strdl.config.setup_sources
function M.setup(opts)
  return M.setup_sources(opts, {})
end

--- Session-only settings editable from the sidebar at runtime.
--
-- Paths in this allowlist can be changed with `M.set` without touching project
-- config files; explicit setup and project config still take precedence on
-- reload. Audio entries are forwarded to the hidden engine on the next
-- hello/connect.
-- In-memory, session-only edits exposed by the sidebar Settings section.
-- Project config and explicit setup() still take precedence on reload.
local SETTABLE = {
  ['reference.sidebar.width'] = true,
  ['reference.sidebar.follow_cursor'] = true,
  ['reference.sidebar.default_section'] = true,
  ['reference.sidebar.icons'] = true,
  ['reference.sidebar.relative_numbers'] = true,
  ['visual.enable'] = true,
  ['visual.image.fps'] = true,
  ['visual.image.max_frame_bytes'] = true,
  ['visual.source_highlight.enable'] = true,
  ['visual.background.scrim'] = true,
  ['visual.background.high_contrast'] = true,
  ['runtime.eval.auto_eval_mode'] = true,
  ['runtime.eval.debounce_ms'] = true,
  ['runtime.history.max_entries'] = true,
  -- Web REPL audio parity: sent to the hidden engine on the next hello/connect.
  ['runtime.audio.max_polyphony'] = true,
  ['runtime.audio.multi_channel_orbits'] = true,
  ['runtime.audio.audio_device_name'] = true,
  ['diagnostics.update_in_insert'] = true,
  ['lsp.completion.autotrigger'] = true,
  ['lsp.completion.identifier_trigger'] = true,
  ['lsp.completion.widget_options'] = true,
  ['ui.statusline'] = true,
  ['ui.eval_marks'] = true,
  ['ui.logs'] = true,
}

-- Read-only view of the session-only allowlist, used by the sidebar's Reset
-- Settings row to restore setup() defaults without touching config files.
--- List the session-only config paths that may be changed at runtime.
--
-- Returns a sorted list of the `SETTABLE` allowlist keys, used by the sidebar
-- Settings section and its Reset Settings row to restore setup defaults.
---@return string[] Sorted dotted paths.
function M.settable()
  local paths = {}
  for path in pairs(SETTABLE) do
    paths[#paths + 1] = path
  end
  table.sort(paths)
  return paths
end

--- Apply a validated session-only config edit.
--
-- Requires a successful prior setup. Rejects non-string or non-allowlisted
-- paths, and validates a copied config before committing. Module-local
-- `last_errors` is saved and restored around validation so a rejected edit does
-- not clobber setup errors. No notification is emitted on failure.
---@param path string Dotted config path from `M.settable()`.
---@param value any New value for the path.
---@return boolean True when the edit was applied.
---@return table|nil Error table on failure: `not_setup`, `readonly_path`, or
--   the validation error list.
---@see strdl.config.settable
function M.set(path, value)
  if not current then
    return false, { code = 'not_setup', message = 'config is not initialized' }
  end
  if type(path) ~= 'string' or not SETTABLE[path] then
    return false, { code = 'readonly_path', message = 'setting is read-only: ' .. tostring(path) }
  end
  local candidate = copy(current)
  set_path(candidate, vim.split(path, '.', { plain = true }), value)
  local saved_errors = last_errors
  last_errors = {}
  validate(candidate)
  local errors = last_errors
  last_errors = saved_errors
  if #errors > 0 then
    return false, errors
  end
  current = candidate
  return true, nil
end

--- Return the active configuration.
---@return table|nil The installed config, or nil before a successful setup.
function M.get()
  return current
end

--- Return a fresh copy of the canonical defaults.
---@return table Deep copy of the default configuration tree.
function M.defaults()
  return copy(defaults)
end

--- Return a copy of the last validation error list.
---@return string[] Error strings from the most recent validation, possibly empty.
function M.errors()
  return copy(last_errors)
end

--- Extract the forwarded LSP settings subset.
--
-- Reads from the active config or defaults and returns only
-- `strudelLsp.diagnostics.enabled`, a copy of `strudelLsp.diagnostics.severity`
-- and `strudelLsp.inlayHints.enabled`. Other server settings are deliberately
-- not forwarded to strudel-lsp-server.
---@return table The exact settings table sent to the server.
function M.lsp_settings()
  local src = (current or defaults).lsp.settings
  local strudelLsp = src.strudelLsp or {}
  local diagnostics = strudelLsp.diagnostics or {}
  local inlay_hints = strudelLsp.inlayHints or {}

  return {
    strudelLsp = {
      diagnostics = {
        enabled = diagnostics.enabled,
        severity = copy(diagnostics.severity or {}),
      },
      inlayHints = {
        enabled = inlay_hints.enabled,
      },
    },
  }
end

return M
