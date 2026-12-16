--- Local audio output device discovery and picker for strdl.nvim.
--
-- Probes PulseAudio/PipeWire, ALSA or macOS system_profiler with read-only
-- local commands, then offers a normal-mode list picker. No browser, network,
-- runtime session or telemetry is required: the picker works with
-- `runtime.enable = false` and `provider = 'noop'`. Probes and platform can be
-- injected so deterministic tests never touch real hardware.
---@module 'strdl.audio_devices'

local M = {}

--- Maximum number of device names returned by `available()`.
local MAX_DEVICES = 64
--- Timeout in milliseconds for each local probe command.
local COMMAND_TIMEOUT_MS = 3000
--- Namespace used for the picker's selection highlight extmark.
local PICKER_NS = vim.api.nvim_create_namespace('strdl_audio_devices_picker')
--- Namespace used for the picker's key-legend highlight extmarks.
local HINT_NS = vim.api.nvim_create_namespace('strdl_audio_devices_hint')
local HINT = '  i: filter | j/k: move | <CR>: select | Esc: cancel'

--- Strip surrounding whitespace from a value.
---@param value any Value converted to a string before trimming.
---@return string The trimmed text.
---@private
local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

-- Local, read-only probes. No network, no plugin telemetry, no browser needed:
-- the picker works with runtime.enable = false and provider = 'noop'.
--- Probe audio outputs with a read-only local command.
--
-- Runs the command through `vim.system` and calls back with trimmed standard
-- output on success or nil on failure, missing executable or raised error.
-- `vim.system`'s exit callback is a fast event, so delivery is deferred to the
-- main loop to avoid E5560 when the caller opens a float.
---@param cmd string[] Command and arguments to execute.
---@param callback callback Called as `(stdout|nil)` on the main loop.
---@see strdl.audio_devices.available
---@private
---@return nil Nothing; the function acts through side effects.
local function default_runner(cmd, callback)
  -- vim.system's exit callback is a fast event; UI work must be deferred to
  -- the main loop so opening the float never raises E5560.
  --- Deliver a probe result on the main loop.
  --
  -- Schedules the callback when invoked from Neovim's fast event context so
  -- picker UI work never raises E5560.
  ---@param output string|nil Captured probe output, or nil on failure.
  ---@private
  local function done(output)
    if type(vim.schedule) == 'function' then
      vim.schedule(function() callback(output) end)
    else
      callback(output)
    end
  end
  if vim.fn.executable(cmd[1]) ~= 1 then
    done(nil)
    return
  end
  local ok = pcall(vim.system, cmd, { text = true, timeout = COMMAND_TIMEOUT_MS }, function(result)
    done(result.code == 0 and result.stdout or nil)
  end)
  if not ok then
    done(nil)
  end
end

--- Extract sink descriptions from `pactl list sinks` output.
---@param output string|nil Command output; nil is treated as empty.
---@param add callback Callback invoked once per description found.
---@private
---@return nil Nothing; the function acts through side effects.
local function parse_pactl(output, add)
  for line in (output or ''):gmatch('[^\n]+') do
    local description = line:match('^%s*Description:%s*(.+)$')
    if description then
      add(description)
    end
  end
end

--- Extract device names from `aplay -l` output.
--
-- Used as a fallback on systems without PulseAudio/PipeWire.
---@param output string|nil Command output; nil is treated as empty.
---@param add callback Callback invoked once per device name found.
---@private
---@return nil Nothing; the function acts through side effects.
local function parse_aplay(output, add)
  for line in (output or ''):gmatch('[^\n]+') do
    local description = line:match('device%s+%d+:%s*([^,%[]+)')
    if description then
      add(description)
    end
  end
end

--- Extract output device names from `system_profiler SPAudioDataType` output.
--
-- Detects output-capable devices from indented labels and output markers.
---@param output string|nil Command output; nil is treated as empty.
---@param add callback Callback invoked once per output device found.
---@private
---@return nil Nothing; the function acts through side effects.
local function parse_macos(output, add)
  local name, is_output = nil, false
  --- Commit the pending macOS device entry when it is an output.
  --
  -- Resets the parser state after adding the current name.
  ---@private
  local function flush()
    if name and is_output then
      add(name)
    end
    name, is_output = nil, false
  end
  for line in (output or ''):gmatch('[^\n]+') do
    local indent, label = line:match('^(%s*)(.-):%s*$')
    if indent and #indent <= 8 and label and label ~= '' then
      flush()
      name = trim(label)
    elseif name and (line:find('Default Output Device:', 1, true)
        or line:find('Output Source:', 1, true)
        or line:find('Output Channels:', 1, true)) then
      is_output = true
    end
  end
  flush()
end

-- Returns a sorted list of sink names. `runner` and `platform` are injectable
-- so the deterministic gate never probes the developer's audio hardware.
--- Discover available audio output device names.
--
-- Probes the local platform read-only: `system_profiler` on macOS, otherwise
-- `pactl list sinks` with an `aplay -l` fallback. Names are trimmed, deduped,
-- sorted and capped at `MAX_DEVICES`. `runner` and `platform` are injectable
-- so the deterministic gate never probes real hardware. No network, browser,
-- runtime session or telemetry is involved.
---@param opts table|nil Options: `runner` function and `platform` string (`mac` or `linux`).
---@param callback callback|nil Called as `(string[])` with the sorted names.
---@see strdl.audio_devices.default_runner
---@return nil Nothing; the function acts through side effects.
function M.available(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end
  local runner = opts.runner or default_runner
  local platform = opts.platform or (vim.fn.has('mac') == 1 and 'mac' or 'linux')
  local names, seen = {}, {}

  --- Add a unique, trimmed device name to the result.
  --
  -- Empty names and duplicates are ignored.
  ---@param value string Candidate device name.
  ---@private
  local function add(value)
    local name = trim(value)
    if name == '' or seen[name] then
      return
    end
    seen[name] = true
    names[#names + 1] = name
  end

  --- Sort, cap and deliver the discovered device names.
  --
  -- Trims results beyond `MAX_DEVICES` before calling back.
  ---@private
  local function finish()
    table.sort(names)
    for index = #names, MAX_DEVICES + 1, -1 do
      names[index] = nil
    end
    callback(names)
  end

  if platform == 'mac' then
    runner({ 'system_profiler', 'SPAudioDataType' }, function(output)
      parse_macos(output, add)
      finish()
    end)
    return
  end

  -- pactl reports the friendly sink descriptions Chromium uses as Web Audio
  -- labels. aplay is a fallback for systems without PulseAudio/PipeWire.
  runner({ 'pactl', 'list', 'sinks' }, function(output)
    parse_pactl(output, add)
    if #names > 0 then
      finish()
      return
    end
    runner({ 'aplay', '-l' }, function(fallback)
      parse_aplay(fallback, add)
      finish()
    end)
  end)
end

--- Define the picker's selection and key-legend highlights as defaults.
--
-- Only sets `StrdlHoverTitle` and `StrdlConsoleKey` when absent, so user and
-- colorscheme definitions win.
---@see strdl.audio_devices.pick
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_highlight()
  if vim.fn.hlexists('StrdlHoverTitle') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlHoverTitle', {
      bold = true,
      fg = '#7ec8e3',
      default = true,
    })
  end
  if vim.fn.hlexists('StrdlConsoleKey') == 0 then
    vim.api.nvim_set_hl(0, 'StrdlConsoleKey', {
      bold = true,
      fg = '#d19a66',
      default = true,
    })
  end
end

--- Colour the key legend in the picker buffer.
--
-- Finds the constant hint row and marks each key label (`i`, `j/k`, `<CR>`,
-- `Esc`) with `StrdlConsoleKey`, leaving the action words plain. Stale marks
-- are cleared first so a re-render never leaves duplicates behind.
---@param bufnr bufnr Picker buffer holding the rendered hint row.
---@note Side effect: sets extmarks in the hint namespace.
---@private
---@return nil Nothing; the function acts through side effects.
local function highlight_hint_keys(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, HINT_NS, 0, -1)
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line == HINT then
      for _, token in ipairs({ 'i', 'j/k', '<CR>', 'Esc' }) do
        local start = line:find(token, 1, true)
        if start then
          vim.api.nvim_buf_set_extmark(bufnr, HINT_NS, index - 1, start - 1, {
            end_col = start - 1 + #token, hl_group = 'StrdlConsoleKey',
          })
        end
      end
      return
    end
  end
end

-- Normal-mode list picker: the cursor is the selection, so j/k, arrows,
-- mouse clicks and built-in scrolling all work even for long lists. `i` opens
-- the filter row for incremental typing; <CR> there returns to the list.
-- Device picking keeps Default (false) and accepts an unmatched typed name;
-- fixed choice lists set include_default/allow_typed to false instead.
--- Open a normal-mode picker for an audio output device.
--
-- Renders a filterable list in a centered scratch float and calls back with
-- the selected value: `false` for the system default, a string for a listed
-- or typed name, or nil when cancelled. The cursor is the selection, so j/k,
-- arrows, mouse clicks and scrolling work; `i` or `/` enters the filter row.
-- Cleans up its autocmds, window, buffer and keymaps on close and restores the
-- source window. No evaluation, runtime session or telemetry is involved.
---@param opts table|nil Options: `items` string[], `current` value, `include_default`,
--   `allow_typed`, `note`, `empty_text`, `title` and `name`.
---@param callback callback|nil Called as `(value|nil)` on selection or cancel.
---@return boolean `true` once the picker has been opened.
---@see strdl.audio_devices.available
function M.pick(opts, callback)
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end

  local entries = {}
  if opts.include_default ~= false then
    entries[1] = { value = false, label = 'Default (use system default)' }
  end
  for _, item in ipairs(opts.items or {}) do
    if type(item) == 'string' and trim(item) ~= '' then
      entries[#entries + 1] = { value = trim(item), label = trim(item) }
    end
  end

  local query = ''
  local filtered = vim.deepcopy(entries)
  local selected = 1
  if opts.current ~= nil then
    for index, entry in ipairs(entries) do
      if entry.value == opts.current then
        selected = index
        break
      end
    end
  end
  -- A note sits between the filter row and the list; entry rows shift by one.
  local list_offset = opts.note and 1 or 0
  local editing = false
  local source_win = vim.api.nvim_get_current_win()
  local width = math.max(30, math.min(64, vim.o.columns - 6))
  local height = math.max(6, math.min(#filtered + 3 + list_offset, 18))
  local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))

  ensure_highlight()
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, opts.name or 'strdl://audio/devices')
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buflisted = false
  local winid = vim.api.nvim_open_win(bufnr, true, {
    relative = 'editor', row = row, col = col, width = width, height = height,
    border = 'rounded', style = 'minimal', focusable = true,
    title = ' ' .. (opts.title or 'Audio Output Device') .. ' ', title_pos = 'center',
  })
  vim.wo[winid].wrap = false
  vim.wo[winid].cursorline = true

  local group = vim.api.nvim_create_augroup('strdl_audio_devices_picker', { clear = true })
  local closed = false
  --- Tear down the picker exactly once.
  --
  -- Deletes the autocmd group, stops insert mode, closes the float, wipes the
  -- scratch buffer and restores the window that was current when the picker
  -- opened. All window and buffer operations are protected with `pcall`.
  ---@private
  local function close()
    if closed then
      return
    end
    closed = true
    pcall(vim.api.nvim_del_augroup_by_id, group)
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    if vim.api.nvim_win_is_valid(winid) then
      pcall(vim.api.nvim_win_close, winid, true)
    end
    if vim.api.nvim_buf_is_valid(bufnr) then
      pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    end
    if vim.api.nvim_win_is_valid(source_win) then
      pcall(vim.api.nvim_set_current_win, source_win)
    end
  end

  --- Highlight the currently selected entry.
  --
  -- Clears the picker namespace and adds an extmark over the selected row.
  ---@private
  local function render_highlight()
    vim.api.nvim_buf_clear_namespace(bufnr, PICKER_NS, 0, -1)
    local row = selected + list_offset
    local line = filtered[selected] and vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
    if line then
      vim.api.nvim_buf_set_extmark(bufnr, PICKER_NS, row, 2, {
        end_col = #line, hl_group = 'StrdlHoverTitle',
      })
    end
  end

  --- Rebuild the picker buffer contents.
  --
  -- Renders the filter row, optional note, filtered entries, an empty-state
  -- hint and the key legend, then refreshes the selection highlight.
  ---@private
  local function render_lines()
    local lines = { '> ' .. query }
    if opts.note then
      lines[#lines + 1] = '  ' .. opts.note
    end
    for _, entry in ipairs(filtered) do
      lines[#lines + 1] = '  ' .. entry.label
    end
    if #filtered == 0 then
      lines[#lines + 1] = '  ' .. (opts.empty_text
        or 'No matching outputs - type a name and press Enter')
    end
    lines[#lines + 1] = HINT
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    highlight_hint_keys(bufnr)
    render_highlight()
  end

  --- Recompute the filtered list from the current query.
  --
  -- Matches labels case-insensitively and moves the selection to the first
  -- result, or to "no selection" when nothing matches.
  ---@private
  local function apply_query()
    filtered = {}
    for _, entry in ipairs(entries) do
      if query == '' or entry.label:lower():find(query:lower(), 1, true) then
        filtered[#filtered + 1] = entry
      end
    end
    selected = #filtered > 0 and 1 or 0
  end

  -- entry_index is 1-based into `filtered`; 0 means "no entry selected".
  -- The filter row is line 1 and an optional note pushes entries further down.
  --- Place the cursor on a filtered entry.
  --
  -- Entry indices are 1-based into `filtered`; 0 targets the filter row. The
  -- optional note shifts entry rows down by one.
  ---@param entry_index number One-based entry index, or 0 for no selection.
  ---@private
  local function set_cursor(entry_index)
    if vim.api.nvim_win_is_valid(winid) then
      local line = entry_index > 0 and (1 + list_offset + entry_index) or 1
      pcall(vim.api.nvim_win_set_cursor, winid, { line, 0 })
    end
  end

  --- Close the picker and return the chosen value.
  ---@param value any Selected device value, including `false` for default.
  ---@private
  local function finish(value)
    close()
    callback(value)
  end

  --- Close the picker and report cancellation as nil.
  ---@private
  local function cancel()
    close()
    callback(nil)
  end

  --- Confirm the highlighted entry, or a typed name when allowed.
  --
  -- Accepts an unmatched typed query when `allow_typed` is not false; with no
  -- entry and no query the picker stays open.
  ---@private
  local function choose()
    local entry = filtered[selected]
    if entry then
      finish(entry.value)
    elseif query ~= '' and opts.allow_typed ~= false then
      finish(query)
    end
  end

  --- Move the selection by a relative number of entries.
  --
  -- Clamps to the filtered list, updates the cursor and refreshes the
  -- highlight. Does nothing when the list is empty.
  ---@param delta number Number of entries to move, positive or negative.
  ---@private
  local function move(delta)
    if #filtered == 0 then
      return
    end
    selected = math.max(1, math.min(#filtered, selected + delta))
    set_cursor(selected)
    render_highlight()
  end

  --- Apply the typed filter and return from insert mode to the list.
  --
  -- Leaves insert mode, reads the query from the filter row, re-filters and
  -- selects the first match.
  ---@private
  local function back_to_list()
    editing = false
    if vim.fn.mode():find('i') then
      vim.cmd('stopinsert')
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '> '
    query = line:match('^> (.*)$') or ''
    apply_query()
    render_lines()
    set_cursor(#filtered > 0 and 1 or 0)
  end

  --- Enter insert mode on the filter row for incremental typing.
  --
  -- Appends at the end of the filter row so the first character goes after the
  -- `> ` prompt instead of before its trailing space, which would leave a
  -- stray space in the query and hide every device.
  ---@private
  local function start_filter()
    editing = true
    if vim.api.nvim_win_is_valid(winid) then
      pcall(vim.api.nvim_win_set_cursor, winid, { 1, 0 })
    end
    vim.cmd('startinsert!')
  end

  local opts_map = { buffer = bufnr, silent = true, nowait = true }
  local title = opts.title or 'Item'
  vim.keymap.set('n', '<CR>', choose, vim.tbl_extend('force', opts_map, { desc = 'Select ' .. title }))
  vim.keymap.set('n', 'q', cancel, vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  vim.keymap.set('n', '<Esc>', cancel, vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  for _, key in ipairs({ 'j', '<Down>', '<C-j>' }) do
    vim.keymap.set('n', key, function() move(1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Next ' .. title }))
  end
  for _, key in ipairs({ 'k', '<Up>', '<C-k>' }) do
    vim.keymap.set('n', key, function() move(-1) end,
      vim.tbl_extend('force', opts_map, { desc = 'Previous ' .. title }))
  end
  vim.keymap.set('n', '<PageDown>', function() move(10) end,
    vim.tbl_extend('force', opts_map, { desc = 'Move ten entries down' }))
  vim.keymap.set('n', '<PageUp>', function() move(-10) end,
    vim.tbl_extend('force', opts_map, { desc = 'Move ten entries up' }))
  vim.keymap.set('n', 'i', start_filter,
    vim.tbl_extend('force', opts_map, { desc = 'Filter entries' }))
  vim.keymap.set('n', '/', start_filter,
    vim.tbl_extend('force', opts_map, { desc = 'Filter entries' }))
  vim.keymap.set('n', '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    local target = pos.line and pos.line - 1 - list_offset or selected
    if target >= 1 and target <= #filtered then
      selected = target
      choose()
    end
  end, vim.tbl_extend('force', opts_map, { desc = 'Select the clicked audio output' }))

  vim.keymap.set('i', '<CR>', back_to_list,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and return to the list' }))
  vim.keymap.set('i', '<Esc>', cancel,
    vim.tbl_extend('force', opts_map, { nowait = false, desc = 'Cancel the picker' }))
  vim.keymap.set('i', '<C-c>', cancel,
    vim.tbl_extend('force', opts_map, { desc = 'Cancel the picker' }))
  vim.keymap.set('i', '<Down>', function() back_to_list(); move(1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and move down' }))
  vim.keymap.set('i', '<Up>', function() back_to_list(); move(-1) end,
    vim.tbl_extend('force', opts_map, { desc = 'Apply the filter and move up' }))

  vim.api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = bufnr, callback = function()
      if closed or editing then
        return
      end
      local line = vim.api.nvim_win_get_cursor(winid)[1]
      if line >= 2 + list_offset and line <= #filtered + 1 + list_offset then
        selected = line - 1 - list_offset
        render_highlight()
      end
    end,
  })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = group, buffer = bufnr, callback = function()
      if closed or not editing then
        return
      end
      local line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or '> '
      query = line:match('^> (.*)$') or line:match('^>? ?(.*)$') or ''
      apply_query()
      render_lines()
      if vim.api.nvim_win_is_valid(winid) then
        -- Rewriting the buffer moves the cursor before the prompt prefix in
        -- insert mode. Restore it past the last byte: in insert mode that is
        -- the end of the line, so typed characters append in order instead of
        -- being inserted before the last query character.
        local prompt = '> ' .. query
        pcall(vim.api.nvim_win_set_cursor, winid, { 1, #prompt })
      end
    end,
  })
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group, buffer = bufnr, callback = cancel,
  })

  render_lines()
  set_cursor(#filtered > 0 and 1 or 0)
  return true
end

return M
