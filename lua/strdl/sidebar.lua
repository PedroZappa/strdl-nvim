local M = {}

local reference = require('strdl.reference')
local dashboard = require('strdl.dashboard')
local eval_module = require('strdl.eval')
local workspace = require('strdl.workspace')
local samples = require('strdl.samples')
local config = require('strdl.config')
local status_module = require('strdl.status')
local logs = require('strdl.logs')
local perf = require('strdl.perf')
local events = require('strdl.events')
local ui = require('strdl.ui')

local NAME = 'strdl://sidebar'
local FILETYPE = 'strdl-sidebar'
local AUGROUP = 'strdl_sidebar'
local WIN_AUGROUP = 'strdl_sidebar_window'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local SECTIONS = { 'patterns', 'sounds', 'reference', 'console', 'settings' }
local SECTION_SET = {}
for _, section in ipairs(SECTIONS) do
  SECTION_SET[section] = true
end
local DEFAULT_SECTION = 'reference'
local SECTION_INFO = {
  patterns = 'Trusted .strudel and .strdl files under the workspace root and configured snippet roots. Enter opens a file without evaluating it.',
  sounds = 'Local sample files and offline synth names. Network sample maps are not listed; Enter opens a scratch buffer.',
  reference = 'Current word, categorized method catalogue, resource links, and recent evaluations. Enter opens detail, i copies an example, / filters.',
  console = 'Runtime status, bounded recent logs, advisory counters, and event schemas. R refreshes this section.',
  settings = 'Read-only configuration values and existing safe toggles. No config write or persistence occurs here.',
}
local SYNTH_NAMES = { 'sine', 'saw', 'triangle', 'square' }
-- Registered by the hidden page (runtime-helper/public/index.html) under
-- ADR-0031. Displayed here only; the plugin never fetches them itself.
local SAMPLE_MAPS = {
  { name = 'tidal-drum-machines', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/tidal-drum-machines.json' },
  { name = 'Dirt-Samples', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/Dirt-Samples.json' },
  { name = 'piano', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/piano.json' },
  { name = 'vcsl', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/vcsl.json' },
  { name = 'mridangam', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/mridangam.json' },
  { name = 'uzu-drumkit', url = 'https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json' },
  { name = 'tidal-drum-machines-alias', url = 'https://raw.githubusercontent.com/todepond/samples/main/tidal-drum-machines-alias.json' },
}
local MAX_PER_CATEGORY = 12
local MAX_REFERENCE_LINES = 48
local MAX_RECENT_EVALS = 3
local MAX_FILES = 60
local MAX_SOUNDS = 32
local MAX_LOG_LINES = 6
local HOVER_NS = vim.api.nvim_create_namespace('strdl_sidebar_hover')

local function ensure_hover_highlight()
  if vim.fn.hlexists('StrdlHoverTitle') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlHoverTitle', {
      bold = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
end

local function show_image_help()
  ui.open_buffer('strdl://image-backend', {
    'strdl.nvim inline image backend',
    '',
    'Visual frames are image-only and inline. There is no text fallback,',
    'alternate backend, or visual window.',
    '',
    '1. Inline visuals need Neovim 0.13+; strdl.nvim installs nothing.',
    '2. Use a Kitty-protocol terminal; :checkhealth vim.health confirms support.',
    '3. In tmux, set -g allow-passthrough on; strdl wraps its own image sends.',
    '4. strdl.nvim defaults visual.inline.image_backend to "vim.ui.img".',
    '5. :checkhealth strdl reports the backend and current image-only mode.',
    '',
    'Then :StrdlEval a pattern with _pianoroll() or _animate({ smear: 0.5 }).',
    'Without a working backend, one notice is shown and zero visuals are drawn.',
  }, nil)
end

local function show_visual_help()
  ui.open_buffer('strdl://visuals', {
    'strdl.nvim inline visuals',
    '',
    'Write a graphics call in a .strudel buffer and evaluate it, for example:',
    '  note("c4 e4 g4")._pianoroll()',
    'The hidden page renders a real @strudel/draw canvas frame and vim.ui.img',
    'places the PNG below its source line.',
    '',
    'Implemented calls: _pianoroll, _punchcard, _spiral, _pitchwheel, _scope,',
    '_spectrum, and the plugin-specific _animate.',
    'There is no text fallback or visual window; :checkhealth strdl reports the',
    'image backend. See docs/VISUAL_MATRIX.md for the manual coverage matrix.',
  }, nil)
end

local RESOURCES = {
  { label = 'Tutorial', command = 'StrdlTutorial' },
  { label = 'Dashboard', command = 'Strdl' },
  { label = 'Snippets', command = 'StrdlSnippets' },
  { label = 'Samples', command = 'StrdlSamples' },
  { label = 'Inline visuals', action = show_visual_help },
  { label = 'Info and health', command = 'StrdlInfo' },
  { label = 'Image backend setup', action = show_image_help },
  { label = 'Help reference', command = 'help strdl.txt' },
}

local state = {
  enabled = false,
  width = 40,
  follow_cursor = false,
  section = DEFAULT_SECTION,
  pinned = nil,
  filter = '',
  winid = nil,
  bufnr = nil,
  augroup = nil,
  win_augroup = nil,
  lines = {},
  entry_at = {},
  resource_at = {},
  file_at = {},
  sound_at = {},
  toggle_at = {},
  setting_at = {},
  tab_spans = {},
  tab_line = nil,
  hover_win = nil,
  hover_timer = nil,
  word_win = nil,
  word_augroup = nil,
  debounce = nil,
}

local close_hover

local function ensure_enabled()
  if not state.enabled then
    vim.notify('strdl.nvim: enable reference.sidebar.enable to use the sidebar',
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  return true
end

local function first_line(value, width)
  local text = tostring(value or ''):gsub('\n', ' ')
  return #text > width and (text:sub(1, width - 1) .. '…') or text
end

local function add_tab_row(lines)
  local text = ''
  local spans = {}
  for _, section in ipairs(SECTIONS) do
    if #spans > 0 then
      text = text .. '|'
    end
    local label = section == state.section and ('[' .. section .. ']') or (' ' .. section .. ' ')
    local start_col = #text + 1
    text = text .. label
    spans[#spans + 1] = { start = start_col, stop = #text, section = section }
  end
  lines[#lines + 1] = text
  state.tab_spans = spans
  state.tab_line = #lines
end

local function render_reference(lines, add, section, entry_at, resource_at)
  section('Current')
  if state.pinned then
    local detail = reference.detail(state.pinned)
    if detail then
      for index = 1, math.min(#detail, 4) do
        add('  ' .. first_line(detail[index], math.max(24, state.width - 4)))
      end
    else
      add('  ' .. state.pinned .. ': no reference entry')
    end
  else
    add('  none — use K or :StrdlReference <word>')
  end

  section('Reference')
  if state.filter ~= '' then
    add('  filter: ' .. state.filter)
  end
  local used = 0
  for _, category in ipairs(reference.categories()) do
    if used >= MAX_REFERENCE_LINES then
      break
    end
    add('  ' .. category.name .. ' (' .. category.count .. ')')
    used = used + 1
    local shown = 0
    for _, entry in ipairs(reference.entries()) do
      if shown >= MAX_PER_CATEGORY or used >= MAX_REFERENCE_LINES then
        break
      end
      local name = entry.name or ''
      local matches = state.filter == ''
        or name:lower():find(state.filter:lower(), 1, true) ~= nil
      local in_category = (entry.category or 'Pattern') == category.name
      if in_category and matches then
        add('    ' .. name)
        entry_at[#lines] = entry
        used = used + 1
        shown = shown + 1
      end
    end
  end
  if used == 0 then
    add('  no matching functions')
  end

  section('Resources')
  for _, resource in ipairs(RESOURCES) do
    add('  ' .. resource.label .. '  ' .. (resource.command and (':' .. resource.command) or '(guide)'))
    resource_at[#lines] = resource
  end

  section('Live set')
  local ok, live = pcall(function()
    return dashboard.state() or {}
  end)
  if ok then
    add('  state: ' .. tostring(live.state))
    add('  provider: ' .. tostring(live.provider))
    add('  consent: ' .. tostring(live.consent))
  else
    add('  unavailable')
  end
  add('  recent evaluations:')
  local recent = eval_module.history({ limit = MAX_RECENT_EVALS }) or {}
  if #recent == 0 then
    add('    none')
  end
  for _, entry in ipairs(recent) do
    add('    ' .. tostring(entry.scope or 'buffer') .. ' buf=' .. tostring(entry.bufnr or '?')
      .. ' ' .. (entry.ok and 'ok' or 'error'))
  end
end

local function render_patterns(lines, add, section, file_at)
  section('Patterns')
  local root = workspace.root() or vim.fn.getcwd()
  local paths = {}
  for _, extension in ipairs({ 'strudel', 'strdl' }) do
    for _, path in ipairs(vim.fn.glob(vim.fs.joinpath(root, '**', '*.' .. extension), true, true)) do
      paths[#paths + 1] = path
    end
  end
  for _, dir in ipairs(config.get().snippets.dirs or {}) do
    for _, extension in ipairs({ 'strudel', 'strdl' }) do
      for _, path in ipairs(vim.fn.glob(vim.fs.joinpath(dir, '**', '*.' .. extension), true, true)) do
        paths[#paths + 1] = path
      end
    end
  end
  table.sort(paths)
  local shown = 0
  local seen = {}
  for _, path in ipairs(paths) do
    if shown >= MAX_FILES then
      break
    end
    if not seen[path] and workspace.is_trusted(path) and vim.fn.filereadable(path) == 1 then
      seen[path] = true
      add('  ' .. (vim.fs.relpath(root, path) or path))
      file_at[#lines] = path
      shown = shown + 1
    end
  end
  if shown == 0 then
    add('  none — add .strudel files under the workspace root')
  end
end

local function render_sounds(lines, add, section, sound_at)
  section('Sounds')
  add('  local samples:')
  local shown = 0
  local entries = {}
  local sample_root = config.get().workspace.sample_root
  if type(sample_root) == 'string' and sample_root ~= ''
    and vim.fn.isdirectory(vim.fs.joinpath(workspace.root() or '', sample_root)) == 1 then
    entries = samples.available({}) or {}
  end
  for _, entry in ipairs(entries) do
    if shown >= MAX_SOUNDS then
      break
    end
    add('    ' .. tostring(entry.name) .. '  ' .. first_line(entry.description, 32))
    sound_at[#lines] = tostring(entry.name)
    shown = shown + 1
  end
  if shown == 0 then
    add('    none — set workspace.sample_root with local audio files')
  end

  section('Offline synths')
  for _, name in ipairs(SYNTH_NAMES) do
    add('    ' .. name)
    sound_at[#lines] = name
  end

  section('Network sample maps')
  for _, map in ipairs(SAMPLE_MAPS) do
    add('    ' .. map.name .. '  ' .. first_line(map.url, 36))
    sound_at[#lines] = map.name
  end
  add('  registered by the hidden page (ADR-0031); not fetched by the sidebar')
end

local function render_console(lines, add, section)
  section('Console')
  local ok_status, live = pcall(status_module.build, {})
  if ok_status then
    add('  state: ' .. tostring(live.state) .. '  provider: ' .. tostring(live.provider))
    add('  consent: ' .. tostring(live.consent) .. '  session: ' .. tostring(live.session))
    add('  eval=' .. tostring(live.evaluating) .. ' pending=' .. tostring(live.pending_eval)
      .. ' logs=' .. tostring(live.log_count))
  else
    add('  status unavailable')
  end

  section('Recent logs')
  local ok_logs, entries = pcall(logs.entries, { limit = MAX_LOG_LINES })
  if ok_logs and type(entries) == 'table' then
    if #entries == 0 then
      add('  none')
    end
    for _, entry in ipairs(entries) do
      add('  ' .. tostring(entry.level or 'info') .. ' ' .. first_line(entry.message, 36))
    end
  else
    add('  unavailable')
  end

  section('Advisory counters')
  local ok_perf, snapshot = pcall(perf.snapshot, {})
  if ok_perf then
    local counters = snapshot.counters or {}
    add('  eval=' .. tostring(counters.eval) .. ' frame=' .. tostring(counters.frame)
      .. ' event=' .. tostring(counters.events))
  else
    add('  unavailable')
  end

  section('Event schemas')
  local names = {}
  for name in pairs(events.schemas() or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  add('  ' .. table.concat(names, ', '))
  add('  R refreshes this section')
end

local function config_value(path)
  local node = config.get() or config.defaults()
  for _, key in ipairs(vim.split(path, '.', { plain = true })) do
    if type(node) ~= 'table' then
      return nil
    end
    node = node[key]
  end
  return node
end

-- Session-only, validated edits (see config.set). Persistent changes still
-- belong in setup() or .strdl/config.json; nothing here writes a file.
local EDITABLE_SETTINGS = {
  { path = 'reference.sidebar.width', label = 'sidebar width', kind = 'number' },
  { path = 'reference.sidebar.follow_cursor', label = 'sidebar follow_cursor', kind = 'boolean' },
  { path = 'reference.sidebar.default_section', label = 'sidebar default_section', kind = 'string' },
  { path = 'visual.enable', label = 'inline visuals', kind = 'boolean' },
  { path = 'visual.image.fps', label = 'visual image fps', kind = 'number' },
  { path = 'visual.source_highlight.enable', label = 'current-note highlight', kind = 'boolean' },
  { path = 'runtime.eval.auto_eval_mode', label = 'auto-eval mode', kind = 'string' },
  { path = 'runtime.eval.debounce_ms', label = 'eval debounce_ms', kind = 'number' },
  { path = 'runtime.history.max_entries', label = 'history max_entries', kind = 'number' },
  { path = 'diagnostics.update_in_insert', label = 'diagnostics in insert', kind = 'boolean' },
  { path = 'lsp.completion.autotrigger', label = 'LSP autotrigger', kind = 'boolean' },
  { path = 'ui.statusline', label = 'statusline', kind = 'boolean' },
  { path = 'ui.eval_marks', label = 'eval marks', kind = 'boolean' },
  { path = 'ui.logs', label = 'logs target', kind = 'string' },
}

local function render_settings(lines, add, section, toggle_at, setting_at)
  section('Settings')
  local cfg = config.get() or config.defaults()
  add('  enable: ' .. tostring(cfg.reference.sidebar.enable) .. '  width: ' .. tostring(cfg.reference.sidebar.width))
  add('  section: ' .. tostring(cfg.reference.sidebar.default_section))
  add('  follow_cursor: ' .. tostring(cfg.reference.sidebar.follow_cursor))
  add('  runtime: enable=' .. tostring(cfg.runtime.enable) .. '  provider=' .. tostring(cfg.runtime.provider))
  add('  autoplay_gesture: ' .. tostring(cfg.runtime.engine.autoplay_gesture))
  add('  visual: enable=' .. tostring(cfg.visual.enable) .. '  backend=' .. tostring(cfg.visual.inline.image_backend))
  add('  snippets.trust_external: ' .. tostring(cfg.snippets.trust_external))

  section('Editable settings (Enter to change)')
  for _, setting in ipairs(EDITABLE_SETTINGS) do
    add('    ' .. setting.label .. ': ' .. tostring(config_value(setting.path)))
    setting_at[#lines] = setting
  end
  add('  session-only; width and inline visuals apply immediately')
  add('  persistent changes belong in setup() or .strdl/config.json')

  section('Actions (Enter to apply)')
  local toggles = {
    {
      label = 'mute / unmute',
      detail = 'Toggles playback muting for the current session. No config file is written.',
      action = function()
        require('strdl.api').mute(nil)
      end,
    },
    {
      label = 'auto-eval toggle',
      detail = 'Enables or disables opt-in auto-evaluation. Defaults to off; refresh_only never starts a set.',
      action = function()
        require('strdl.api').toggle_auto_eval()
      end,
    },
    {
      label = 'grant audio consent',
      detail = 'Grants per-session autoplay consent. It is never persisted.',
      action = function()
        require('strdl.api').grant_autoplay()
      end,
    },
  }
  for _, toggle in ipairs(toggles) do
    add('    ' .. toggle.label)
    toggle_at[#lines] = toggle
  end
end

function M.build()
  local lines = {}
  local entry_at = {}
  local resource_at = {}
  local file_at = {}
  local sound_at = {}
  local toggle_at = {}
  local setting_at = {}
  local function add(value)
    lines[#lines + 1] = tostring(value)
  end
  local function section(title)
    add('')
    add('## ' .. title)
  end

  add_tab_row(lines)
  if state.section == 'patterns' then
    render_patterns(lines, add, section, file_at)
  elseif state.section == 'sounds' then
    render_sounds(lines, add, section, sound_at)
  elseif state.section == 'console' then
    render_console(lines, add, section)
  elseif state.section == 'settings' then
    render_settings(lines, add, section, toggle_at, setting_at)
  else
    render_reference(lines, add, section, entry_at, resource_at)
  end

  state.entry_at = entry_at
  state.resource_at = resource_at
  state.file_at = file_at
  state.sound_at = sound_at
  state.toggle_at = toggle_at
  state.setting_at = setting_at
  return lines, entry_at, resource_at
end

local function apply_lines()
  if type(state.bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local lines = M.build()
  state.lines = lines
  vim.bo[state.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(state.bufnr, 0, -1, true, lines)
  vim.bo[state.bufnr].modifiable = false
end

function M.refresh()
  apply_lines()
  return state.lines
end

function M.set_section(name)
  if not SECTION_SET[name] then
    return false
  end
  if type(state.hover_timer) == 'number' then
    pcall(vim.fn.timer_stop, state.hover_timer)
    state.hover_timer = nil
  end
  if type(state.hover_win) == 'number' and vim.api.nvim_win_is_valid(state.hover_win) then
    pcall(vim.api.nvim_win_close, state.hover_win, true)
  end
  state.hover_win = nil
  state.section = name
  M.refresh()
  return true
end

function M.pin(word)
  if type(word) == 'string' and word ~= '' then
    state.pinned = word
  else
    state.pinned = nil
  end
  M.refresh()
  return state.pinned
end

local function open_float(lines, filetype, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, name)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  if filetype then
    vim.bo[bufnr].filetype = filetype
  end
  local width = 16
  for _, line in ipairs(lines) do
    width = math.max(width, #line)
  end
  width = math.min(width + 2, math.max(20, vim.o.columns - 4))
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'cursor', row = 1, col = 0,
    width = width, height = math.min(#lines, math.max(4, vim.o.lines - 4)),
    border = 'rounded', focusable = true, style = 'minimal',
  })
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      if vim.api.nvim_win_is_valid(winid) then
        vim.api.nvim_win_close(winid, true)
      end
    end, { buffer = bufnr, silent = true, nowait = true, desc = 'Close strdl reference' })
  end
  return winid
end

function M.detail(word)
  local lines = reference.detail(word or state.pinned)
  if not lines then
    return false
  end
  open_float(lines, nil, 'strdl://reference/detail')
  return true
end

function M.example(word)
  local entry = reference.lookup(word or state.pinned)
  if not entry or not entry.examples or #entry.examples == 0 then
    return false
  end
  local lines = vim.split(tostring(entry.examples[1]), '\n')
  open_float(lines, 'strudel', 'strdl://reference/example')
  return true
end

function M.filter(value)
  state.filter = type(value) == 'string' and value or ''
  M.refresh()
end

local function current_line()
  if not M.is_open() or vim.api.nvim_get_current_win() ~= state.winid then
    return nil
  end
  return vim.api.nvim_win_get_cursor(state.winid)[1]
end

local function clicked_tab()
  if not M.is_open() or type(state.tab_line) ~= 'number' then
    return nil
  end
  -- getmousepos() uses lnum/col; some contexts (headless, synthetic clicks)
  -- return no position fields at all.
  local ok, pos = pcall(vim.fn.getmousepos)
  if not ok or type(pos) ~= 'table' then
    return nil
  end
  if type(pos.winid) ~= 'number' or pos.winid ~= state.winid then
    return nil
  end
  if type(pos.lnum) ~= 'number' or type(pos.col) ~= 'number' then
    return nil
  end
  if pos.lnum ~= state.tab_line then
    return nil
  end
  for _, span in ipairs(state.tab_spans or {}) do
    if pos.col >= span.start and pos.col <= span.stop then
      return span.section
    end
  end
  return nil
end

local function open_pattern(path)
  if type(path) ~= 'string' or path == '' then
    return false
  end
  close_hover()
  vim.cmd('edit ' .. vim.fn.fnameescape(path))
  return true
end

local function insert_sound(value)
  ui.open_buffer('strdl://sidebar/sound', {
    's("' .. tostring(value) .. '")',
    '',
    'Scratch buffer only; nothing was evaluated.',
  }, 'strudel')
  return true
end

close_hover = function()
  if type(state.hover_timer) == 'number' then
    pcall(vim.fn.timer_stop, state.hover_timer)
    state.hover_timer = nil
  end
  if type(state.hover_win) == 'number' and vim.api.nvim_win_is_valid(state.hover_win) then
    pcall(vim.api.nvim_win_close, state.hover_win, true)
  end
  state.hover_win = nil
end

local function reference_detail_lines(word)
  if type(word) ~= 'string' or word == '' then
    return nil
  end
  local entry = reference.lookup(word)
  if not entry then
    return nil
  end
  local detail = reference.detail(word)
  local lines
  if detail then
    lines = vim.deepcopy(detail)
    lines[1] = tostring(entry.longname or entry.name or word)
  else
    lines = { tostring(word), '', tostring(entry.description or '') }
  end
  return lines
end

local function hover_lines_for(line)
  if type(line) ~= 'number' then
    return nil
  end
  if line == state.tab_line then
    local _, column = unpack(vim.api.nvim_win_get_cursor(state.winid))
    for _, span in ipairs(state.tab_spans or {}) do
      if column + 1 >= span.start and column + 1 <= span.stop then
        return { '# ' .. span.section, '', SECTION_INFO[span.section] or '' }, span.section
      end
    end
    return nil
  end
  local entry = state.entry_at[line]
  if entry then
    local name = entry.name or ''
    return reference_detail_lines(name)
      or { tostring(name), '', tostring(entry.description or '') }, name
  end
  local resource = state.resource_at[line]
  if resource then
    return {
      '# ' .. resource.label,
      '',
      resource.command and ('Command: :' .. resource.command) or 'Opens an in-Neovim guide.',
      '',
      'Enter activates this resource; nothing is evaluated automatically.',
    }, resource.label
  end
  local path = state.file_at[line]
  if path then
    local lines = {
      '# ' .. (vim.fs.basename(path) or path),
      '',
      'Path: ' .. path,
      '',
      'Enter opens this file without evaluating it.',
    }
    local handle = io.open(path)
    if handle then
      for index = 1, 8 do
        local text = handle:lines()()
        if not text then
          break
        end
        lines[#lines + 1] = text
      end
      handle:close()
    end
    return lines, 'Pattern'
  end
  local sound = state.sound_at[line]
  if sound then
    return {
      '# ' .. sound,
      '',
      'Sound name from the offline bank or a display-only network map registered by the hidden page. Enter opens s("' .. sound .. '") in a scratch buffer.',
      '',
      'No evaluation, audio consent, or network access occurs.',
    }, 'Sound'
  end
  local toggle = state.toggle_at[line]
  if toggle then
    return {
      '# ' .. toggle.label,
      '',
      toggle.detail or 'Applies an existing safe toggle. Does not write config.',
      '',
      'Enter applies this toggle.',
    }, 'Toggle'
  end
  local setting = state.setting_at[line]
  if setting then
    return {
      '# ' .. setting.label,
      '',
      'Config path: ' .. setting.path,
      'Type: ' .. setting.kind,
      '',
      'Enter edits this session-only value; validation matches setup().',
    }, 'Setting'
  end
  return {
    '# ' .. state.section,
    '',
    SECTION_INFO[state.section] or '',
  }, state.section
end

local function hover_placement(lines)
  local screen = vim.fn.win_screenpos(state.winid)
  local sidebar_col = type(screen) == 'table' and type(screen[2]) == 'number' and screen[2] or 0
  local sidebar_row = type(screen) == 'table' and type(screen[1]) == 'number' and screen[1] or 1
  local width = math.min(60, math.max(20, sidebar_col - 2))
  local height = math.min(#lines, 16, math.max(4, vim.o.lines - 2))
  local cursor = vim.api.nvim_win_get_cursor(state.winid)
  local row = sidebar_row - 1 + (type(cursor[1]) == 'number' and cursor[1] - 1 or 0)
  row = math.max(0, math.min(row, math.max(0, vim.o.lines - height - 1)))
  return {
    relative = 'editor',
    row = row,
    col = math.max(0, sidebar_col - width - 1),
    width = width,
    height = height,
    border = 'rounded',
    focusable = false,
  }
end

local function open_preview(lines, placement)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].filetype = 'markdown'
  if #lines > 0 then
    ensure_hover_highlight()
    vim.api.nvim_buf_set_extmark(bufnr, HOVER_NS, 0, 0, {
      hl_group = 'StrdlHoverTitle',
      end_col = #lines[1],
    })
  end
  local winid = vim.api.nvim_open_win(bufnr, false, placement)
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].signcolumn = 'no'
  vim.wo[winid].wrap = true
  return winid
end

local function open_hover_float(lines)
  return open_preview(lines, hover_placement(lines))
end

function M.hover()
  local lines, _ = hover_lines_for(current_line())
  if not lines then
    close_hover()
    return false
  end
  close_hover()
  state.hover_win = open_hover_float(lines)
  return true
end

local function word_placement(lines)
  local width = math.min(50, math.max(24, vim.o.columns - 4))
  local height = math.min(#lines, 12, math.max(4, vim.o.lines - 4))
  return {
    relative = 'editor',
    row = math.max(0, vim.o.lines - height - 2),
    col = math.max(0, vim.o.columns - width - 2),
    width = width,
    height = height,
    border = 'rounded',
    focusable = false,
  }
end

function M.close_word()
  if state.word_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.word_augroup)
    state.word_augroup = nil
  end
  if type(state.word_win) == 'number' and vim.api.nvim_win_is_valid(state.word_win) then
    pcall(vim.api.nvim_win_close, state.word_win, true)
  end
  state.word_win = nil
end

-- :StrdlReference <word> shows only a compact reference popup in the bottom
-- right. The full sidebar is not opened or focused.
function M.show_word(word)
  M.close_word()
  local lines = reference_detail_lines(word)
  if not lines then
    vim.notify('strdl.nvim: no reference entry for ' .. tostring(word),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  state.word_win = open_preview(lines, word_placement(lines))
  local bufnr = vim.api.nvim_win_get_buf(state.word_win)
  local opts = { buffer = bufnr, silent = true, nowait = true }
  for _, key in ipairs({ 'q', '<Esc>', '<CR>' }) do
    vim.keymap.set('n', key, M.close_word,
      vim.tbl_extend('force', opts, { desc = 'Close Strudel reference popup' }))
  end
  state.word_augroup = vim.api.nvim_create_augroup('strdl_sidebar_word', { clear = true })
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = state.word_augroup, once = true, callback = M.close_word,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = state.word_augroup, once = true, callback = M.close_word,
  })
  return true
end

local function change_setting(setting)
  local value = config_value(setting.path)
  if setting.kind == 'boolean' then
    local ok, err = config.set(setting.path, not value)
    if not ok then
      vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
        .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if setting.path == 'visual.enable' then
      require('strdl.visual').set_enabled(not value)
    elseif setting.path == 'visual.source_highlight.enable' then
      require('strdl.visual.source_highlight').set_enabled(not value)
    elseif setting.path == 'reference.sidebar.follow_cursor' then
      state.follow_cursor = not value
    end
    M.refresh()
    return
  end
  vim.ui.input({
    prompt = setting.label .. ' (' .. setting.kind .. '): ',
    default = tostring(value),
  }, function(input)
    if input == nil or input == '' then
      return
    end
    local parsed = input
    if setting.kind == 'number' then
      parsed = tonumber(input)
      if parsed == nil then
        vim.notify('strdl.nvim: ' .. setting.path .. ' expects a number',
          vim.log.levels.WARN, { title = 'strdl.nvim' })
        return
      end
    end
    local ok, err = config.set(setting.path, parsed)
    if not ok then
      vim.notify('strdl.nvim: cannot set ' .. setting.path .. ': '
        .. (type(err) == 'table' and table.concat(err, '; ') or tostring(err)),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if setting.path == 'reference.sidebar.width' then
      M.resize(parsed)
    end
    M.refresh()
  end)
end

local function actions()
  if not vim.api.nvim_buf_is_valid(state.bufnr) then
    return
  end
  local opts = { buffer = state.bufnr, silent = true, nowait = true }
  vim.keymap.set('n', 'q', M.close, vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar' }))
  vim.keymap.set('n', '<Esc>', M.close, vim.tbl_extend('force', opts, { desc = 'Close Strudel sidebar' }))
  vim.keymap.set('n', 'K', function()
    M.hover()
  end, vim.tbl_extend('force', opts, { desc = 'Show Strudel hover details' }))
  vim.keymap.set('n', '<LeftMouse>', function()
    local section = clicked_tab()
    if section then
      M.set_section(section)
      return
    end
    local keys = vim.api.nvim_replace_termcodes('<LeftMouse>', true, false, true)
    vim.api.nvim_feedkeys(keys, 'n', false)
  end, vim.tbl_extend('force', opts, { desc = 'Click a Strudel sidebar tab' }))
  vim.keymap.set('n', '<Tab>', function()
    for index, section in ipairs(SECTIONS) do
      if section == state.section then
        M.set_section(SECTIONS[(index % #SECTIONS) + 1])
        return
      end
    end
  end, vim.tbl_extend('force', opts, { desc = 'Next Strudel sidebar tab' }))
  for index, section in ipairs(SECTIONS) do
    vim.keymap.set('n', tostring(index), function()
      M.set_section(section)
    end, vim.tbl_extend('force', opts, { desc = 'Open Strudel sidebar ' .. section }))
  end
  vim.keymap.set('n', 'R', function()
    M.refresh()
  end, vim.tbl_extend('force', opts, { desc = 'Refresh Strudel sidebar' }))
  vim.keymap.set('n', '+', function()
    M.resize(state.width + 2)
  end, vim.tbl_extend('force', opts, { desc = 'Widen Strudel sidebar' }))
  vim.keymap.set('n', '-', function()
    M.resize(state.width - 2)
  end, vim.tbl_extend('force', opts, { desc = 'Narrow Strudel sidebar' }))
  vim.keymap.set('n', '<CR>', function()
    local line = current_line()
    if not line then
      return
    end
    if line == state.tab_line then
      local _, column = unpack(vim.api.nvim_win_get_cursor(state.winid))
      for _, span in ipairs(state.tab_spans or {}) do
        if column + 1 >= span.start and column + 1 <= span.stop then
          M.set_section(span.section)
          return
        end
      end
      return
    end
    local entry = state.entry_at[line]
    if entry then
      -- The hover already shows full detail; Enter must not open a second
      -- window over the same information.
      return
    end
    local resource = state.resource_at[line]
    if resource then
      if resource.action then
        resource.action()
      else
        vim.cmd(resource.command)
      end
      return
    end
    local path = state.file_at[line]
    if path then
      open_pattern(path)
      return
    end
    local sound = state.sound_at[line]
    if sound then
      insert_sound(sound)
      return
    end
    local toggle = state.toggle_at[line]
    if toggle then
      toggle.action()
      M.refresh()
      return
    end
    local setting = state.setting_at[line]
    if setting then
      change_setting(setting)
      return
    end
  end, vim.tbl_extend('force', opts, { desc = 'Open Strudel reference or resource' }))
  vim.keymap.set('n', 'i', function()
    local line = current_line()
    local entry = line and state.entry_at[line] or nil
    if entry then
      M.example(entry.name)
    end
  end, vim.tbl_extend('force', opts, { desc = 'Copy Strudel example to a scratch buffer' }))
  vim.keymap.set('n', '/', function()
    vim.ui.input({ prompt = 'Filter reference: ' }, function(value)
      M.filter(value)
    end)
  end, vim.tbl_extend('force', opts, { desc = 'Filter Strudel reference' }))
end

local function clamp_width(width)
  return math.max(20, math.min(100, math.floor(width)))
end

function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

function M.resize(width)
  if not M.is_open() or type(width) ~= 'number' then
    return false
  end
  state.width = clamp_width(width)
  pcall(vim.api.nvim_win_set_width, state.winid, state.width)
  return true
end

local function sync_width()
  if not M.is_open() then
    return
  end
  local width = vim.api.nvim_win_get_width(state.winid)
  if type(width) == 'number' then
    state.width = clamp_width(width)
  end
end

function M.open(opts)
  if not ensure_enabled() then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  if type(opts.word) == 'string' then
    state.pinned = opts.word
  end
  if M.is_open() then
    M.refresh()
    return state.winid
  end

  state.bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, state.bufnr, NAME)
  vim.bo[state.bufnr].buftype = 'nofile'
  vim.bo[state.bufnr].bufhidden = 'wipe'
  vim.bo[state.bufnr].buflisted = false
  vim.bo[state.bufnr].filetype = FILETYPE
  apply_lines()

  -- A normal right-hand split is resizable with :vertical resize, <C-w>>/<C-w><,
  -- and mouse drags, while still opening without taking focus.
  local original_win = vim.api.nvim_get_current_win()
  vim.cmd('noautocmd botright vsplit')
  state.winid = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.winid, state.bufnr)
  vim.api.nvim_win_set_width(state.winid, state.width)
  vim.api.nvim_set_current_win(original_win)
  vim.wo[state.winid].number = false
  vim.wo[state.winid].relativenumber = false
  vim.wo[state.winid].signcolumn = 'no'
  actions()

  state.win_augroup = vim.api.nvim_create_augroup(WIN_AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('WinClosed', {
    group = state.win_augroup, pattern = tostring(state.winid),
    callback = function() M.close() end,
  })
  vim.api.nvim_create_autocmd('VimResized', {
    group = state.win_augroup, callback = function()
      if M.is_open() and vim.api.nvim_win_get_width(state.winid) > vim.o.columns - 1 then
        M.resize(vim.o.columns - 1)
      end
    end,
  })
  pcall(vim.api.nvim_create_autocmd, 'WinResized', {
    group = state.win_augroup, callback = sync_width,
  })
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = state.win_augroup, buffer = state.bufnr, callback = function()
      if type(state.hover_timer) == 'number' then
        pcall(vim.fn.timer_stop, state.hover_timer)
      end
      state.hover_timer = vim.defer_fn(function()
        state.hover_timer = nil
        M.hover()
      end, 90)
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = state.win_augroup, buffer = state.bufnr, callback = close_hover,
  })
  if state.follow_cursor then
    vim.api.nvim_create_autocmd('CursorMoved', {
      group = state.win_augroup,
      callback = function()
        if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
          return
        end
        if vim.bo.filetype ~= 'strudel' then
          return
        end
        if state.debounce then
          pcall(vim.fn.timer_stop, state.debounce)
        end
        state.debounce = vim.defer_fn(function()
          local bufnr = vim.api.nvim_get_current_buf()
          local row, col = unpack(vim.api.nvim_win_get_cursor(0))
          local word = reference.word_at(bufnr, row - 1, col)
          if word and reference.lookup(word) then
            M.pin(word)
          end
        end, 250)
      end,
    })
  end
  return state.winid
end

function M.close()
  close_hover()
  if state.debounce then
    pcall(vim.fn.timer_stop, state.debounce)
    state.debounce = nil
  end
  if state.win_augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.win_augroup)
    state.win_augroup = nil
  end
  if state.winid and vim.api.nvim_win_is_valid(state.winid) then
    pcall(vim.api.nvim_win_close, state.winid, true)
  end
  if state.bufnr and vim.api.nvim_buf_is_valid(state.bufnr) then
    vim.api.nvim_buf_delete(state.bufnr, { force = true })
  end
  state.winid, state.bufnr = nil, nil
  return true
end

function M.toggle(word)
  if M.is_open() then
    M.close()
    return false
  end
  M.open({ word = word })
  return M.is_open()
end

function M.setup(opts)
  M.shutdown()
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.enable == true
  state.width = type(opts.width) == 'number' and math.max(20, math.min(100, math.floor(opts.width))) or 40
  state.follow_cursor = opts.follow_cursor == true
  state.section = SECTION_SET[opts.default_section] and opts.default_section or DEFAULT_SECTION
  state.pinned = nil
  state.filter = ''
  if state.enabled then
    state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
    vim.api.nvim_create_autocmd('VimLeavePre', {
      group = state.augroup, callback = function() M.shutdown() end,
    })
    vim.api.nvim_create_autocmd('User', {
      group = state.augroup, pattern = 'StrdlStatusChanged',
      callback = function(args)
        if STOP_STATES[(args.data or {}).state] then
          M.close()
        end
      end,
    })
  end
  return state.enabled
end

function M.status()
  return {
    enable = state.enabled,
    open = M.is_open(),
    section = state.section,
    pinned = state.pinned,
    filter = state.filter,
    follow_cursor = state.follow_cursor,
    width = state.width,
  }
end

function M.shutdown()
  M.close()
  M.close_word()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  state.enabled = false
  state.section = DEFAULT_SECTION
  state.pinned = nil
  state.filter = ''
  state.lines = {}
  state.entry_at = {}
  state.resource_at = {}
  state.file_at = {}
  state.sound_at = {}
  state.toggle_at = {}
  state.tab_spans = {}
  state.tab_line = nil
end

return M
