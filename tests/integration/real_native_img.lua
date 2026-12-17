--- Opt-in check of the Neovim 0.13 `vim.ui.img` contract and native backend.
--
-- This is an OPT-IN check that requires explicit environment gates and a real
-- dependency: Neovim 0.13+ with `vim.ui.img`, a PNG fixture supplied via
-- `STRDL_NATIVE_IMG_PNG`, and a terminal that answers the Kitty APC query. In a
-- tmux session with `allow-passthrough` enabled it validates strdl's DCS
-- passthrough wrapper instead. It is NEVER part of `make check` or `make
-- verify`; run it only through `make real-native-img` in a real TUI. Results
-- are written to `STRDL_NATIVE_IMG_OUT` when set and echoed to stdout.
---@module 'tests.integration.real_native_img'

-- Opt-in Neovim 0.13 vim.ui.img check. Never part of tests/run.sh.
-- Runs in a real TUI: vim.ui.img._supported needs stdout_tty and a terminal
-- that answers the Kitty APC query. Inside tmux that query is consumed by
-- tmux, so the same check validates strdl's DCS-passthrough wrapper instead.
local result = {}
--- Append one result line to the accumulated report.
---@param line string Result line to record, including its `PASS`/`FAIL`/`SKIP` label.
---@return nil The line is appended to the module-local `result` list.
local function report(line) result[#result + 1] = line end
--- Emit the accumulated report to its optional output file and stdout.
--
-- Writes the report lines to `STRDL_NATIVE_IMG_OUT` when that path is set, then
-- echoes every line to stdout. It does not exit Neovim itself; callers decide
-- whether to follow a failure with `cq!`.
---@return nil Results are written to the optional output file and to stdout.
local function finish()
  local path = vim.env.STRDL_NATIVE_IMG_OUT
  if path and path ~= '' then
    vim.fn.writefile(result, path)
  end
  for _, line in ipairs(result) do
    io.stdout:write(line .. '\n')
  end
end

local version = vim.version()
if version.major == 0 and (version.minor or 0) < 13 then
  report(string.format('SKIP: Neovim %d.%d does not provide vim.ui.img',
    version.major, version.minor or 0))
  finish()
  return
end
if type(vim.ui) ~= 'table' or type(vim.ui.img) ~= 'table'
  or type(vim.ui.img.set) ~= 'function' or type(vim.ui.img.get) ~= 'function'
  or type(vim.ui.img.del) ~= 'function' then
  report('FAIL: vim.ui.img set/get/del are unavailable')
  finish()
  vim.cmd('cq!')
end

local png_path = vim.env.STRDL_NATIVE_IMG_PNG
local file = type(png_path) == 'string' and io.open(png_path, 'rb') or nil
if not file then
  report('FAIL: opt-in check has no PNG fixture; run it through make real-native-img')
  finish()
  vim.cmd('cq!')
end
file = assert(file, 'file is available')
local png = file:read('*a')
file = assert(file, 'file is available')
file:close()

local tmux = type(vim.env.TMUX) == 'string' and vim.env.TMUX ~= ''
if tmux then
  local lines = vim.fn.systemlist('tmux show-options -gv allow-passthrough 2>/dev/null')
  if lines[1] ~= 'on' then
    report('SKIP: tmux allow-passthrough is off; set it on to use inline images in tmux')
    finish()
    return
  end
else
  local supported, message = vim.ui.img._supported({ timeout = 1500 })
  if supported ~= true then
    report('SKIP: terminal does not support the Kitty image protocol'
      .. (message and (': ' .. tostring(message)) or ''))
    finish()
    return
  end
end

-- Record the final bytes handed to the UI so we can verify the tmux wrapper.
local sends = {}
local original_send = vim.api.nvim_ui_send
--- Capture UI sends while forwarding them to the real UI channel.
--
-- Temporary monkeypatch that records each payload in `sends` before delegating
-- to the saved original, so the check can verify tmux DCS wrapping. Restored
-- to `original_send` after the native render/clear sequence.
-- Forwards the UI payload and any extra arguments to the saved sender.
---@type fun(data: string, ...: any): any
local send = original_send
rawset(vim.api, 'nvim_ui_send', function(data, ...)
  sends[#sends + 1] = data
  return send(data, ...)
end)

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
local native = require('strdl.visual.native_img')
native.setup({ backend = 'vim.ui.img' }, vim.ui.img)
vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'note("c4")._pianoroll()' })
local rendered = native.render(0, 0, { path = png_path, width = 2, height = 1 })
local placed = native.status().images
local cleared = native.clear(0, 'default')
vim.api.nvim_ui_send = original_send

if not rendered or placed ~= 1 or not cleared then
  report(string.format('FAIL: native render/clear mismatch (render=%s images=%s clear=%s)',
    tostring(rendered), tostring(placed), tostring(cleared)))
  finish()
  vim.cmd('cq!')
end

local wrapped = 0
for _, data in ipairs(sends) do
  if type(data) == 'string' and data:sub(1, 7) == '\27Ptmux;' then
    wrapped = wrapped + 1
  end
end
if tmux and wrapped == 0 then
  report('FAIL: tmux session produced no DCS-passthrough image sends')
  finish()
  vim.cmd('cq!')
end

if not tmux then
  local placement = vim.ui.img.set(png, { row = 1, col = 1, width = 1, height = 1, zindex = 10 })
  if type(placement) ~= 'number' then
    report('FAIL: vim.ui.img.set did not return a numeric placement id')
    finish()
    vim.cmd('cq!')
  end
  local opts = vim.ui.img.get(placement)
  if type(opts) ~= 'table' or opts.row ~= 1 or opts.col ~= 1 then
    report('FAIL: vim.ui.img.get did not return the placed options')
    finish()
    vim.cmd('cq!')
  end
  vim.ui.img.set(placement, { row = 2, col = 1 })
  local updated = vim.ui.img.get(placement)
  if type(updated) ~= 'table' or updated.row ~= 2 then
    report('FAIL: vim.ui.img.set(id, opts) did not update placement')
    finish()
    vim.cmd('cq!')
  end
  vim.ui.img.del(placement)
  if vim.ui.img.get(placement) ~= nil then
    report('FAIL: vim.ui.img.del did not remove the image')
    finish()
    vim.cmd('cq!')
  end
end

if tmux then
  report(string.format('PASS: native backend rendered via tmux DCS passthrough on Neovim %d.%d (%d sends wrapped)',
    version.major, version.minor or 0, wrapped))
else
  report(string.format('PASS: vim.ui.img set/get/update/del and native render on Neovim %d.%d',
    version.major, version.minor or 0))
end
finish()
