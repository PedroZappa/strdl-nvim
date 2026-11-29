local M = {}

local accessibility = require('strdl.visual.accessibility')

M.BACKEND_ORDER = { 'vim.ui.img', 'image.nvim', 'ueberzugpp', 'ansi', 'ascii' }
M.NAME_SET = {}
for _, name in ipairs(M.BACKEND_ORDER) do
  M.NAME_SET[name] = true
end

local Selector = {}
Selector.__index = Selector

local function default_write_lines(bufnr, lines)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local modifiable = vim.api.nvim_buf_get_option(bufnr, 'modifiable')
  if not modifiable then
    vim.api.nvim_buf_set_option(bufnr, 'modifiable', true)
  end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or {})
  vim.api.nvim_buf_set_option(bufnr, 'modifiable', modifiable)
  return true
end

local function text_lines(name, frame, context)
  local view = context and context.view or frame.view or '-'
  local layout = context and context.layout or '-'
  local source = context and context.source or frame.source or '-'
  local tags = accessibility.tags(context and context.accessible or {})
  local line = 'source=' .. tostring(source) .. ' view=' .. tostring(view)
    .. ' layout=' .. tostring(layout)
  if tags ~= '' then
    line = line .. ' ' .. tags
  end
  return {
    'strdl visual (' .. name .. ')',
    line,
    'seq=' .. tostring(frame.seq or 0) .. ' size=' .. tostring(frame.width or 0) .. 'x'
      .. tostring(frame.height or 0) .. ' bytes=' .. tostring(frame.bytes or 0),
  }
end

local function wrap(name, impl, options)
  local write_lines = options.write_lines or default_write_lines
  return {
    name = name,
    impl = impl,
    render = function(frame, context)
      if type(impl) == 'table' then
        if type(impl.render) == 'function' then
          local ok, result = pcall(impl.render, frame, context)
          if not ok then
            error(result, 0)
          end
          return result ~= false
        end
        if type(impl.show) == 'function' then
          local ok, result = pcall(impl.show, frame, context)
          if not ok then
            error(result, 0)
          end
          return result ~= false
        end
      end
      if type(impl) == 'function' then
        local ok, result = pcall(impl, frame, context)
        if not ok then
          error(result, 0)
        end
        return result ~= false
      end
      if context and context.bufnr then
        write_lines(context.bufnr, text_lines(name, frame, context))
      end
      return true
    end,
  }
end

local function can_execute(name, options)
  if type(options.executable) == 'function' then
    return options.executable(name) == true
  end
  return vim.fn.executable(name) == 1
end

local function probe(name, options)
  local injected = options.features and options.features[name]
  if injected == false then
    return nil
  end
  if injected ~= nil then
    return injected
  end

  if name == 'vim.ui.img' then
    local module = type(vim.ui) == 'table' and vim.ui.img or nil
    if type(module) == 'table'
      and (type(module.new) == 'function' or type(module.show) == 'function' or type(module.render) == 'function') then
      return module
    end
  elseif name == 'image.nvim' then
    local module = package.loaded['image']
    if type(module) ~= 'table' then
      local ok, loaded = pcall(require, 'image')
      if ok and type(loaded) == 'table' then
        module = loaded
      end
    end
    if type(module) == 'table'
      and (module.api ~= nil or module.Image ~= nil or type(module.render) == 'function') then
      return module
    end
  elseif name == 'ueberzugpp' then
    if can_execute('ueberzugpp', options) then
      return { name = name }
    end
  elseif name == 'ansi' then
    if can_execute('chafa', options) or can_execute('viu', options) then
      return { name = name }
    end
  elseif name == 'ascii' then
    return { name = name }
  end
  return nil
end

function M.detect(options)
  options = options or {}
  local available = {}
  for _, name in ipairs(M.BACKEND_ORDER) do
    local impl = probe(name, options)
    if impl ~= nil then
      available[name] = impl
    end
  end
  return available
end

function M.new(options)
  options = options or {}
  local requested = options.backend
  if requested == nil then
    requested = 'auto'
  end
  if requested == false then
    return setmetatable({
      name = 'disabled',
      explicit = true,
      enabled = false,
      candidates = {},
      accessible = accessibility.normalize(options.accessible),
    }, Selector)
  end
  if not M.NAME_SET[requested] and requested ~= 'auto' then
    return nil, { code = 'backend_unavailable', message = 'Unknown image backend: ' .. tostring(requested) }
  end

  local available = M.detect(options)
  local candidate_names = {}
  if requested == 'auto' then
    for _, name in ipairs(M.BACKEND_ORDER) do
      if available[name] ~= nil then
        candidate_names[#candidate_names + 1] = name
      end
    end
  else
    if available[requested] == nil then
      return nil, {
        code = 'backend_unavailable',
        message = 'Explicit image backend ' .. requested .. ' is unavailable',
      }
    end
    candidate_names[1] = requested
  end

  local candidates = {}
  for _, name in ipairs(candidate_names) do
    candidates[#candidates + 1] = wrap(name, available[name], options)
  end

  return setmetatable({
    name = candidate_names[1] or 'disabled',
    explicit = requested ~= 'auto',
    enabled = #candidates > 0,
    candidates = candidates,
    accessible = accessibility.normalize(options.accessible),
  }, Selector)
end

function Selector:select()
  local names = {}
  for _, candidate in ipairs(self.candidates) do
    names[#names + 1] = candidate.name
  end
  return {
    name = self.name,
    explicit = self.explicit,
    enabled = self.enabled,
    candidates = names,
  }
end

function Selector:render(frame, context, on_diagnostic)
  if not self.enabled then
    return false, { code = 'backend_disabled', message = 'Image backend is disabled' }, {}
  end

  local render_context = vim.deepcopy(type(context) == 'table' and context or {})
  render_context.accessible = vim.tbl_deep_extend(
    'force',
    self.accessible or accessibility.normalize(),
    type(context) == 'table' and type(context.accessible) == 'table' and context.accessible or {}
  )

  local failures = {}
  for _, candidate in ipairs(self.candidates) do
    local ok, result = pcall(candidate.render, frame, render_context)
    local failed = not ok or result == false
    if not failed then
      return true, candidate.name, failures
    end

    local failure = {
      name = candidate.name,
      code = ok and 'backend_failed' or 'backend_error',
      message = ok and 'backend returned a failure' or tostring(result),
    }
    failures[#failures + 1] = failure
    if on_diagnostic then
      pcall(on_diagnostic, failure)
    end
    if self.explicit then
      break
    end
  end

  return false, failures[#failures] or {
    code = 'backend_unavailable',
    message = 'No image backend is available',
  }, failures
end

return M
