--- Bounded, human-visible replay of real Hydra PNGs in Neovim.
--
--- Loaded by the opt-in Hydra visual wizard with `:luafile`. It reads a manifest
--- written by `make real-engine-hydra`, renders those real captured frames with
--- the shipped `vim.ui.img` backend, and is meant to be watched in a real
--- terminal. No browser is launched here and no packet leaves the machine.
---@module 'tests.integration.hydra_visual_render'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local native = require('strdl.visual.native_img')

local manifest_path = os.getenv('STRDL_HYDRA_MANIFEST')
if type(manifest_path) ~= 'string' or manifest_path == '' then
  print('HYDRA_RENDER ok=false reason=no_manifest')
  return
end
local handle = io.open(manifest_path, 'r')
if not handle then
  print('HYDRA_RENDER ok=false reason=unreadable_manifest')
  return
end
local manifest_text = handle:read('*a')
handle:close()
local frames = vim.json.decode(manifest_text)
if type(frames) ~= 'table' or #frames == 0 then
  print('HYDRA_RENDER ok=false reason=empty_manifest')
  return
end

local mode = os.getenv('STRDL_HYDRA_RENDER_MODE') or 'single'
local bufnr = vim.api.nvim_get_current_buf()

--- Find the Strudel line directly below the generated case anchor.
---@return number|nil Zero-based source row, or nil when the anchor is absent.
---@private
local function anchor_row()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for index, line in ipairs(lines) do
    if line:find('HYDRA ANCHOR', 1, true) then
      local row = index
      if row < #lines then
        return row
      end
      return nil
    end
  end
  return nil
end

local row = anchor_row()
if not row then
  print('HYDRA_RENDER ok=false reason=no_anchor')
  return
end

local available = native.setup({ backend = 'vim.ui.img' })
native.install_autocmds()
if not available then
  print('HYDRA_RENDER ok=false reason=backend_unavailable mode=' .. mode)
  return
end

--- Render one manifest frame at the anchor row with explicit widget metadata.
---@param frame table Manifest entry with path, seq, width and height.
---@param key string Widget key identifying the placement.
---@param seq number Sequence number used for stacking and freshness.
---@return boolean True when the backend accepted the frame.
---@private
local function render_frame(frame, key, seq)
  return native.render(bufnr, row, {
    path = frame.path,
    pixel_width = frame.width,
    pixel_height = frame.height,
    widget_key = key,
    widget_type = 'hydra',
    seq = seq,
  })
end

--- Print the final probe status for the operator and the handoff log.
---@param ok boolean Whether the render sequence completed.
---@param detail string Short outcome or reason.
---@private
---@return nil Nothing; the function acts through side effects.
local function report(ok, detail)
  -- The renderer records why each placement succeeded or was withheld. Showing
  -- it here separates an off-screen source or rejected placement from a real
  -- terminal that reports success but draws no image.
  local outcomes = vim.json.encode(native.status().frames or {})
  local text = string.format('HYDRA_RENDER ok=%s mode=%s frames=%d outcomes=%s %s',
    tostring(ok), mode, #frames, outcomes, detail)
  print(text)
  vim.notify(text, ok and vim.log.levels.INFO or vim.log.levels.WARN,
    { title = 'strdl.nvim' })
end

local timer = vim.uv.new_timer()
vim.api.nvim_create_autocmd('VimLeavePre', {
  once = true,
  callback = function()
    if timer then
      timer:stop()
      timer:close()
    end
    native.shutdown()
  end,
})

if mode == 'capability' then
  report(true, 'available=true')
  return
end

if mode == 'single' then
  local ok = render_frame(frames[1], 'hydra:0', frames[1].seq or 1)
  report(ok, ok and 'placed=1' or 'reason=render_failed')
  return
end

if mode == 'stack' then
  local first = render_frame(frames[1], 'hydra:0', 1)
  local second = render_frame(frames[math.min(2, #frames)], 'hydra:1', 2)
  report(first and second, 'placed=2')
  return
end

if mode == 'background' then
  local ok = native.render(bufnr, 0, {
    path = frames[1].path,
    pixel_width = frames[1].width,
    pixel_height = frames[1].height,
    widget_key = 'hydra:background',
    widget_type = 'hydra',
    seq = frames[1].seq or 1,
    presentation = 'background',
  })
  report(ok, ok and 'background=1' or 'reason=render_failed')
  return
end

if mode == 'edit' then
  render_frame(frames[1], 'hydra:0', 1)
  local before_row = row
  -- Insert directly above the source line: the extmark and its image should
  -- both move down one screen row after the scheduled refresh.
  vim.api.nvim_buf_set_lines(bufnr, row, row, false, { '-- wizard inserted above anchor' })
  native.schedule_refresh()
  vim.defer_fn(function()
    report(true, string.format('anchor_row %d->%d lines=%d',
      before_row, row + 1, vim.api.nvim_buf_line_count(bufnr)))
  end, 500)
  vim.defer_fn(function()
    vim.api.nvim_buf_set_lines(bufnr, row, row + 1, false, {})
  end, 6000)
  return
end

-- 'refresh' and 'stress' run a bounded replay so a person can watch changes.
local ticks = mode == 'stress' and 32 or 12
local interval = mode == 'stress' and 250 or 300
local current = 0
timer:start(0, interval, function()
  current = current + 1
  vim.schedule(function()
    local frame = frames[((current - 1) % #frames) + 1]
    render_frame(frame, 'hydra:0', current)
  end)
  if current >= ticks then
    timer:stop()
    timer:close()
    timer = nil
    vim.schedule(function()
      report(true, 'replayed=' .. tostring(ticks))
    end)
  end
end)
report(true, 'replay_started=' .. tostring(ticks))
