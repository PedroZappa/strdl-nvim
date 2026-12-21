--- Neovim-side measurement for the R-108 visual engine baseline.
--
--- Feeds real captured Hydra PNG paths through the shipped `vim.ui.img`
--- renderer with an injected fake API, in an idle scenario and an active
--- editing scenario. A short timer runs throughout so event-loop responsiveness
--- is observable. No real terminal image is drawn and no browser is launched.
--- Invoked only by `make visual-engine-baseline` with `STRDL_VISUAL_MANIFEST`.
---@module 'tests.integration.visual_engine_baseline'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local native = require('strdl.visual.native_img')

local manifest_path = os.getenv('STRDL_VISUAL_MANIFEST')
if type(manifest_path) ~= 'string' or manifest_path == '' then
  error('STRDL_VISUAL_MANIFEST must name a local JSON manifest')
end
local handle = assert(io.open(manifest_path, 'r'), 'cannot read visual manifest')
local manifest_text = handle:read('*a')
handle:close()
local manifest = vim.json.decode(manifest_text)
if type(manifest) ~= 'table' or #manifest == 0 then
  error('visual manifest must contain at least one frame')
end

-- tmux placement queries would add unrelated timing variance.
vim.env.TMUX = nil

--- Return a high-resolution monotonic timestamp in nanoseconds.
---@return number Nanosecond timestamp used to derive duration samples.
---@private
local function now_ns()
  local uv = vim.uv or vim.loop
  if uv and uv.hrtime then
    return uv.hrtime()
  end
  return math.floor(os.clock() * 1000000000)
end

local calls = { create = 0, update = 0, delete = 0 }

--- Build a `vim.ui.img`-shaped fake that records placement calls.
---@return table Fake API exposing `set` and `del` without a real UI.
---@private
local function fake_api()
  return {
    set = function(data_or_id)
      if type(data_or_id) == 'string' then
        calls.create = calls.create + 1
        return 1000 + calls.create
      end
      calls.update = calls.update + 1
      return data_or_id
    end,
    del = function()
      calls.delete = calls.delete + 1
      return true
    end,
  }
end

native.setup({ backend = 'vim.ui.img' }, fake_api())

local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(bufnr)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'osc(10, 0.1, 1.2).out(o0)' })

local ticks = 0
local timer = assert(vim.uv.new_timer())
timer:start(5, 5, function()
  ticks = ticks + 1
end)

--- Render every manifest frame, optionally editing the buffer before each one.
---
--- Measures synchronous `native_img.render` time in milliseconds and lets the
--- event loop run briefly between frames so the shared timer can fire. Buffer
--- edits change only a comment line; the source pattern text is never relied
--- on for placement because the renderer receives an explicit widget key.
---@param active boolean True to interleave an edit with each render.
---@return number[] Millisecond render samples, one per manifest frame.
---@return string[] Failure descriptions, empty when every render succeeded.
---@return number Timer ticks observed during the scenario.
---@private
local function scenario(active)
  local samples = {}
  local failures = {}
  local tick_before = ticks
  for _, frame in ipairs(manifest) do
    if active then
      vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, {
        string.format('-- edit %d', frame.seq),
      })
    end
    local started = now_ns()
    local ok = native.render(bufnr, 0, {
      path = frame.path,
      pixel_width = frame.width,
      pixel_height = frame.height,
      widget_key = 'hydra:0',
      widget_type = 'hydra',
      seq = frame.seq,
    })
    samples[#samples + 1] = (now_ns() - started) / 1000000
    if not ok then
      failures[#failures + 1] = 'render_failed:' .. tostring(frame.seq)
    end
    vim.wait(5)
  end
  return samples, failures, ticks - tick_before
end

local idle_samples, idle_failures, idle_ticks = scenario(false)
local edit_samples, edit_failures, edit_ticks = scenario(true)

timer:stop()
timer:close()

---@type table
local result = {
  schema = 'strdl/visual-baseline/1',
  frames = #manifest,
  idle = { samples = idle_samples, ticks = idle_ticks, failures = idle_failures },
  editing = { samples = edit_samples, ticks = edit_ticks, failures = edit_failures },
  calls = calls,
}
print('BASELINE_RESULT ' .. vim.json.encode(result))
