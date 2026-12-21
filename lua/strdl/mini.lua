--- Pure mini-notation node selection over a Tree-sitter syntax tree.
--
-- Finds `mini_step`, `mini_subsequence` and `mini_euclidean` nodes without
-- adding a query file or mutating the buffer. The selector works on any object
-- exposing the Tree-sitter node methods `type`, `named_child_count`,
-- `named_child` and `range`, so deterministic specs can use fakes. Semantic
-- behavior stays with the LSP; this module only resolves source ranges.
---@module 'strdl.mini'

local M = {}

--- Kind names accepted by the selector.
M.KINDS = { step = 'mini_step', subsequence = 'mini_subsequence', euclidean = 'mini_euclidean' }

--- Allowed Tree-sitter node types.
local TYPES = {
  mini_step = true,
  mini_subsequence = true,
  mini_euclidean = true,
}

--- Maximum tree depth visited by a selection.
local MAX_DEPTH = 64

--- Read a node's type without letting a malformed node abort selection.
---@param node table|userdata Tree-sitter node.
---@return string|nil Node type, or nil when unavailable.
---@private
local function node_type(node)
  if type(node) ~= 'table' and type(node) ~= 'userdata' then
    return nil
  end
  local ok, value = pcall(function() return node:type() end)
  return ok and type(value) == 'string' and value or nil
end

--- Read a node's zero-based range without letting a malformed node abort.
---@param node table|userdata Tree-sitter node.
---@return number|nil Start row.
---@return number|nil Start column.
---@return number|nil End row.
---@return number|nil End column.
---@private
local function node_range(node)
  local ok, sr, sc, er, ec = pcall(function() return node:range() end)
  if not ok or type(sr) ~= 'number' or type(sc) ~= 'number'
    or type(er) ~= 'number' or type(ec) ~= 'number' then
    return nil, nil, nil, nil
  end
  return sr, sc, er, ec
end

--- Collect matching nodes in document order.
---@param root table|userdata Tree-sitter root node.
---@param wanted table Set of accepted node type names.
---@return table[] Descriptors with `node`, `kind` and range fields.
---@private
local function collect(root, wanted)
  local found = {}
  ---@param node table|userdata Current node.
  ---@param depth number Remaining depth budget.
  local function visit(node, depth)
    if depth > MAX_DEPTH or type(node) ~= 'table' and type(node) ~= 'userdata' then
      return
    end
    local kind = node_type(node)
    if kind and wanted[kind] then
      local sr, sc, er, ec = node_range(node)
      if sr then
        found[#found + 1] = {
          node = node, kind = kind,
          start_row = sr, start_col = sc, end_row = er, end_col = ec,
        }
      end
    end
    local ok, count = pcall(function() return node:named_child_count() end)
    if not ok or type(count) ~= 'number' then
      return
    end
    for index = 0, math.min(count - 1, 1024) do
      local child_ok, child = pcall(function() return node:named_child(index) end)
      if child_ok and child then
        visit(child, depth + 1)
      end
    end
  end
  visit(root, 0)
  return found
end

--- Test whether a descriptor contains a zero-based position.
---@param item table Collected descriptor.
---@param row number Zero-based row.
---@param col number Zero-based byte column.
---@return boolean True when the position lies inside the node.
---@private
local function contains(item, row, col)
  if row < item.start_row or row > item.end_row then
    return false
  end
  if row == item.start_row and col < item.start_col then
    return false
  end
  if row == item.end_row and col > item.end_col then
    return false
  end
  return true
end

--- Select one mini node from a syntax tree.
---
--- `opts.kind` accepts `step`, `subsequence`, `euclidean` or `any` (default).
--- `opts.index` is a one-based ordinal, default 1. When `opts.row`/`opts.col`
--- are given, only nodes containing that position are considered, narrowest
--- first. Malformed selectors and absent nodes return nil so callers can refuse
--- the operation explicitly.
---@param root table|userdata Tree-sitter root node.
---@param opts table|nil Selection options.
---@param text_of callback|nil Optional `node -> string` text resolver.
---@return table|nil Descriptor with `kind`, range fields and optional `text`.
function M.select(root, opts, text_of)
  local options = type(opts) == 'table' and opts or {}
  local kind = options.kind or 'any'
  local index = options.index or 1
  if kind ~= 'any' and not M.KINDS[kind] then
    return nil
  end
  if type(index) ~= 'number' or index < 1 or index ~= math.floor(index) then
    return nil
  end
  local wanted = kind == 'any' and TYPES or { [M.KINDS[kind]] = true }
  local found = collect(root, wanted)
  if type(options.row) == 'number' and type(options.col) == 'number' then
    local inside = {}
    for _, item in ipairs(found) do
      if contains(item, options.row, options.col) then
        inside[#inside + 1] = item
      end
    end
    table.sort(inside, function(left, right)
      local left_size = (left.end_row - left.start_row) * 1e6
        + (left.end_col - left.start_col)
      local right_size = (right.end_row - right.start_row) * 1e6
        + (right.end_col - right.start_col)
      return left_size < right_size
    end)
    found = inside
  end
  local item = found[index]
  if not item then
    return nil
  end
  local result = {
    kind = item.kind,
    start_row = item.start_row,
    start_col = item.start_col,
    end_row = item.end_row,
    end_col = item.end_col,
  }
  if type(text_of) == 'function' then
    local ok, value = pcall(text_of, item.node)
    if ok and type(value) == 'string' then
      result.text = value
    end
  end
  return result
end

return M
