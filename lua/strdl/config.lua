local M = {}

M.PROTOCOL_VERSION = 'strdl/1'
M.CONFIG_VERSION = 1

local defaults = {
  config_version = 1,

  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    pin = '2.1.1',
    language = 'strudel',
    scope = 'source.strdl',
    auto_install = false,
  },

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.5.0',
    root_markers = { 'package.json', '.git' },
    settings = {
      strudelLsp = {
        diagnostics = { enabled = true, severity = {} },
        inlayHints = { enabled = false },
      },
    },
    completion = { autotrigger = true },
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
  },

  debug = { enable = false, level = 'info', include_code = false },

  visual = {
    -- :StrdlVisual opts in to image-only frames; eval is audio-only by default.
    enable = false,
    inline = { image_backend = 'vim.ui.img' },
    image = { fps = 12, max_frame_bytes = 1048576 },
    -- Editor decoration for the currently sounding mini-notation token.
    source_highlight = {
      enable = true,
      highlight = 'StrdlVisualSource',
      max_entries = 64,
    },
  },

  snippets = {
    dirs = {},
    trust_external = 'warn',
  },

  workspace = {
    config_file = '.strdl/config.json',
    sample_root = 'samples',
    store_state = true,
  },

  session = { persist = false },

  reference = {
    sidebar = {
      enable = true, width = 52, follow_cursor = false, default_section = 'reference',
      icons = true,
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

local current = nil
local last_errors = {}
local notices = {}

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

local function path_to_string(path)
  return table.concat(path, '.')
end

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

local function note(message, level)
  notices[#notices + 1] = { message = message, level = level or vim.log.levels.WARN }
end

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

local function positive_number(value)
  return type(value) == 'number' and value > 0
end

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

local function optional_table_or_false(value)
  return value == false or type(value) == 'table'
end

local function optional_string_or_false(value)
  return value == false or type(value) == 'string'
end

local function nonnegative_number(value)
  return type(value) == 'number' and value >= 0
end

local function validate(cfg)
  local runtime = cfg.runtime

  if type(cfg.lsp.enable) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.enable must be a boolean'
  end
  if not string_list(cfg.lsp.cmd) then
    last_errors[#last_errors + 1] = 'lsp.cmd must be a non-empty string list'
  end
  if cfg.lsp.pin ~= '1.5.0' then
    last_errors[#last_errors + 1] = 'lsp.pin must be 1.5.0'
  end
  if not string_list(cfg.lsp.root_markers) then
    last_errors[#last_errors + 1] = 'lsp.root_markers must be a non-empty string list'
  end
  if type(cfg.lsp.completion.autotrigger) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.completion.autotrigger must be a boolean'
  end
  if type(cfg.lsp.semantic_tokens) ~= 'boolean' then
    last_errors[#last_errors + 1] = 'lsp.semantic_tokens must be a boolean'
  end
  if not one_of(cfg.lsp.folding, { 'treesitter', 'lsp' }) then
    last_errors[#last_errors + 1] = 'lsp.folding must be treesitter or lsp'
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
  if type(cfg.reference) ~= 'table' or type(cfg.reference.sidebar) ~= 'table' then
    last_errors[#last_errors + 1] = 'reference.sidebar must be a table'
  else
    if type(cfg.reference.sidebar.enable) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.enable must be a boolean'
    end
    if not positive_number(cfg.reference.sidebar.width)
      or cfg.reference.sidebar.width < 20 or cfg.reference.sidebar.width > 100 then
      last_errors[#last_errors + 1] = 'reference.sidebar.width must be between 20 and 100'
    end
    if type(cfg.reference.sidebar.follow_cursor) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.follow_cursor must be a boolean'
    end
    if type(cfg.reference.sidebar.icons) ~= 'boolean' then
      last_errors[#last_errors + 1] = 'reference.sidebar.icons must be a boolean'
    end
    local sections = { patterns = true, sounds = true, reference = true, console = true, settings = true }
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
  elseif type(runtime.engine.url) == 'string' and runtime.engine.url == '' then
    last_errors[#last_errors + 1] = 'runtime.engine.url must not be empty'
  end
  if not optional_string_or_false(runtime.engine.chromium) then
    last_errors[#last_errors + 1] = 'runtime.engine.chromium must be false or a string'
  elseif type(runtime.engine.chromium) == 'string' and runtime.engine.chromium == '' then
    last_errors[#last_errors + 1] = 'runtime.engine.chromium must not be empty'
  end
  if not string_array(runtime.engine.launch_args) then
    last_errors[#last_errors + 1] = 'runtime.engine.launch_args must be a string list'
  end
  if not nonnegative_number(runtime.engine.cdp_port) then
    last_errors[#last_errors + 1] = 'runtime.engine.cdp_port must be non-negative'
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
  if type(runtime.io.osc.host) ~= 'string' or runtime.io.osc.host == '' then
    last_errors[#last_errors + 1] = 'runtime.io.osc.host must be a non-empty string'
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

  if cfg.parser.abi ~= 15 then
    last_errors[#last_errors + 1] = 'parser.abi must be 15'
  end
  if cfg.parser.pin ~= '2.1.1' then
    last_errors[#last_errors + 1] = 'parser.pin must be 2.1.1'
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
  if not one_of(cfg.debug.level, { 'debug', 'info', 'warn', 'error' }) then
    last_errors[#last_errors + 1] = 'debug.level must be debug, info, warn, or error'
  end
end

local function publish_notices()
  for _, entry in ipairs(notices) do
    vim.notify(entry.message, entry.level, { title = 'strdl.nvim' })
  end
  notices = {}
end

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

function M.setup(opts)
  return M.setup_sources(opts, {})
end

-- In-memory, session-only edits exposed by the sidebar Settings section.
-- Project config and explicit setup() still take precedence on reload.
local SETTABLE = {
  ['reference.sidebar.width'] = true,
  ['reference.sidebar.follow_cursor'] = true,
  ['reference.sidebar.default_section'] = true,
  ['reference.sidebar.icons'] = true,
  ['visual.enable'] = true,
  ['visual.image.fps'] = true,
  ['visual.image.max_frame_bytes'] = true,
  ['visual.source_highlight.enable'] = true,
  ['runtime.eval.auto_eval_mode'] = true,
  ['runtime.eval.debounce_ms'] = true,
  ['runtime.history.max_entries'] = true,
  -- Web REPL audio parity: sent to the hidden engine on the next hello/connect.
  ['runtime.audio.max_polyphony'] = true,
  ['runtime.audio.multi_channel_orbits'] = true,
  ['runtime.audio.audio_device_name'] = true,
  ['diagnostics.update_in_insert'] = true,
  ['lsp.completion.autotrigger'] = true,
  ['ui.statusline'] = true,
  ['ui.eval_marks'] = true,
  ['ui.logs'] = true,
}

-- Read-only view of the session-only allowlist, used by the sidebar's Reset
-- Settings row to restore setup() defaults without touching config files.
function M.settable()
  local paths = {}
  for path in pairs(SETTABLE) do
    paths[#paths + 1] = path
  end
  table.sort(paths)
  return paths
end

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

function M.get()
  return current
end

function M.defaults()
  return copy(defaults)
end

function M.errors()
  return copy(last_errors)
end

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
