local M = {}

-- Advisory layering values passed to extmarks. Providers pick a layer rather
-- than inventing priorities, but remain free to supply a numeric priority.
M.PRIORITY = { background = 1, content = 100, overlay = 200 }

local namespaces = {}
local tracked = {}
local owned_highlights = {}

local ALLOWED = {
  'end_row', 'end_col', 'hl_group', 'virt_text', 'virt_text_pos',
  'virt_lines', 'virt_lines_above', 'virt_lines_overflow', 'priority',
  'sign_text', 'sign_hl_group', 'conceal', 'spell', 'ephemeral', 'id',
}

local function check_provider(provider)
  if type(provider) ~= 'string' or provider == '' then
    error('strdl.editor: provider must be a non-empty string', 3)
  end
end

local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 3)
  end
end

local function check_spec(spec)
  if type(spec) ~= 'table' then
    error('strdl.editor: decoration spec must be a table', 3)
  end
  if type(spec.row) ~= 'number' or spec.row < 0 then
    error('strdl.editor: spec.row must be a non-negative number', 3)
  end
  if type(spec.col) ~= 'number' or spec.col < 0 then
    error('strdl.editor: spec.col must be a non-negative number', 3)
  end
  if spec.end_row ~= nil and (type(spec.end_row) ~= 'number' or spec.end_row < spec.row) then
    error('strdl.editor: spec.end_row must be a number at or after spec.row', 3)
  end
  if spec.end_col ~= nil and type(spec.end_col) ~= 'number' then
    error('strdl.editor: spec.end_col must be a number', 3)
  end
  if spec.hl_group ~= nil and type(spec.hl_group) ~= 'string' then
    error('strdl.editor: spec.hl_group must be a string', 3)
  end
  if spec.priority ~= nil and type(spec.priority) ~= 'number' then
    error('strdl.editor: spec.priority must be a number', 3)
  end
  if spec.virt_text ~= nil and type(spec.virt_text) ~= 'table' then
    error('strdl.editor: spec.virt_text must be a table of chunks', 3)
  end
  if spec.virt_lines ~= nil and type(spec.virt_lines) ~= 'table' then
    error('strdl.editor: spec.virt_lines must be a table of lines', 3)
  end
end

local function track(bufnr, provider, mark_id)
  tracked[bufnr] = tracked[bufnr] or {}
  tracked[bufnr][provider] = tracked[bufnr][provider] or {}
  tracked[bufnr][provider][mark_id] = true
end

-- Returns true when fn ran immediately, false when it had to be scheduled.
-- A scheduled call cannot return an extmark id to its caller.
function M.call(fn)
  if type(fn) ~= 'function' then
    error('strdl.editor: callback must be a function', 2)
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
    return false
  end
  fn()
  return true
end

function M.namespace(provider)
  check_provider(provider)
  if not namespaces[provider] then
    namespaces[provider] = vim.api.nvim_create_namespace('strdl_editor_' .. provider)
  end
  return namespaces[provider]
end

function M.providers()
  local ids = vim.tbl_keys(namespaces)
  table.sort(ids)
  return ids
end

function M.set(bufnr, provider, spec)
  check_buffer(bufnr)
  check_provider(provider)
  check_spec(spec)
  local ns = M.namespace(provider)
  local opts = {}
  for _, key in ipairs(ALLOWED) do
    if spec[key] ~= nil then
      opts[key] = spec[key]
    end
  end
  local mark_id
  M.call(function()
    mark_id = vim.api.nvim_buf_set_extmark(bufnr, ns, spec.row, spec.col, opts)
    track(bufnr, provider, mark_id)
  end)
  return mark_id
end

-- Replace all of a provider's decorations on one buffer in a single pass:
-- one namespace clear followed by the new extmarks. No buffer lines change.
function M.apply(bufnr, provider, entries)
  check_buffer(bufnr)
  check_provider(provider)
  if type(entries) ~= 'table' then
    error('strdl.editor: entries must be an array of decoration specs', 2)
  end
  for _, entry in ipairs(entries) do
    check_spec(entry)
  end
  local ns = M.namespace(provider)
  local ids = {}
  M.call(function()
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    if tracked[bufnr] then
      tracked[bufnr][provider] = nil
    end
    for _, entry in ipairs(entries) do
      local opts = {}
      for _, key in ipairs(ALLOWED) do
        if entry[key] ~= nil then
          opts[key] = entry[key]
        end
      end
      local mark_id = vim.api.nvim_buf_set_extmark(bufnr, ns, entry.row, entry.col, opts)
      ids[#ids + 1] = mark_id
      track(bufnr, provider, mark_id)
    end
  end)
  return ids
end

function M.remove(bufnr, provider, mark_id)
  check_buffer(bufnr)
  check_provider(provider)
  if type(mark_id) ~= 'number' then
    error('strdl.editor: mark id must be a number', 2)
  end
  local ns = M.namespace(provider)
  local removed = false
  M.call(function()
    removed = vim.api.nvim_buf_del_extmark(bufnr, ns, mark_id)
    if tracked[bufnr] and tracked[bufnr][provider] then
      tracked[bufnr][provider][mark_id] = nil
    end
  end)
  return removed
end

function M.clear(bufnr, provider)
  check_buffer(bufnr)
  check_provider(provider)
  local ns = M.namespace(provider)
  M.call(function()
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    if tracked[bufnr] then
      tracked[bufnr][provider] = nil
    end
  end)
end

function M.clear_provider(provider)
  check_provider(provider)
  local ns = namespaces[provider]
  if not ns then
    return false
  end
  M.call(function()
    for bufnr, providers in pairs(tracked) do
      if providers[provider] then
        if vim.api.nvim_buf_is_valid(bufnr) then
          vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
        end
        providers[provider] = nil
      end
    end
  end)
  return true
end

function M.clear_buffer(bufnr)
  if type(bufnr) ~= 'number' then
    return false
  end
  local providers = tracked[bufnr]
  if not providers then
    return false
  end
  M.call(function()
    for provider in pairs(providers) do
      local ns = namespaces[provider]
      if ns and vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
      end
    end
    tracked[bufnr] = nil
  end)
  return true
end

function M.clear_all()
  for bufnr, providers in pairs(tracked) do
    for provider in pairs(providers) do
      local ns = namespaces[provider]
      if ns and vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
      end
    end
  end
  tracked = {}
end

function M.highlight(name, opts)
  if type(name) ~= 'string' or name == '' then
    error('strdl.editor: highlight name must be a non-empty string', 2)
  end
  if type(opts) ~= 'table' then
    error('strdl.editor: highlight opts must be a table', 2)
  end
  local definition = vim.tbl_extend('force', { default = true }, opts)
  vim.api.nvim_set_hl(0, name, definition)
  owned_highlights[name] = true
end

function M.clear_highlights()
  for name in pairs(owned_highlights) do
    vim.api.nvim_set_hl(0, name, {})
  end
  owned_highlights = {}
end

function M.reset()
  M.clear_all()
  M.clear_highlights()
  namespaces = {}
  tracked = {}
end

return M
