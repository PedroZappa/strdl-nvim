--- Headless proof that real captured Hydra frames reach Neovim's inline path.
--
--- Invoked by `make real-engine-hydra` after the helper writes a manifest of
--- local PNGs from a real hidden-engine capture. The shipped visual runtime
--- consumes those frames with an injected fake renderer, so no terminal image
--- protocol or browser is opened here. This establishes the editor-side path;
--- the human-visible result is covered by the opt-in wizard.
---@module 'tests.integration.hydra_visual_inline'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local runtime_visual = require('strdl.visual.runtime')

--- Print the result line and exit with the appropriate status.
---@param result table Versioned result payload.
---@param ok boolean Whether the inline path rendered a frame.
---@private
---@return nil Nothing; the function ends the Neovim process.
local function finish(result, ok)
  print('HYDRA_INLINE_RESULT ' .. vim.json.encode(result))
  vim.cmd(ok and 'qa!' or 'cquit 1')
end

local manifest_path = os.getenv('STRDL_HYDRA_MANIFEST')
if type(manifest_path) ~= 'string' or manifest_path == '' then
  finish({ version = 'strdl/hydra-inline/1', error = 'no_manifest' }, false)
  return
end
local handle = io.open(manifest_path, 'r')
if not handle then
  finish({ version = 'strdl/hydra-inline/1', error = 'unreadable_manifest' }, false)
  return
end
local frames = vim.json.decode(handle:read('*a'))
handle:close()
if type(frames) ~= 'table' or #frames == 0 then
  finish({ version = 'strdl/hydra-inline/1', error = 'empty_manifest' }, false)
  return
end

local calls = {}
local renderer = {
  setup = function() end,
  render = function(_, row, opts)
    calls[#calls + 1] = { row = row, opts = opts }
    return true
  end,
  clear = function() end,
  clear_all = function() end,
  status = function() return { images = #calls } end,
}

runtime_visual.setup({
  enable = true,
  editor = {},
  image_backend = 'vim.ui.img',
  image_renderer = renderer,
})
runtime_visual.set_source('hydra', 'inline')

local bufnr = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'osc(10, 0.1, 1.2).out(o0)' })

for _, frame in ipairs(frames) do
  runtime_visual.on_event({
    type = 'visual_image',
    params = {
      source = 'hydra',
      widget_type = 'hydra',
      widget_key = 'hydra:0',
      path = frame.path,
      seq = frame.seq,
      width = frame.width,
      height = frame.height,
    },
  })
end

local last = calls[#calls]
local ok = #calls > 0 and last.opts.widget_key == 'hydra:0'
  and last.opts.seq == frames[#frames].seq
finish({
  version = 'strdl/hydra-inline/1',
  frames = #frames,
  renders = #calls,
  last_seq = last and last.opts.seq or 0,
  widget_key = last and last.opts.widget_key or '',
}, ok)
