--- Deterministic Tree-sitter CST fake for `tree-sitter-strdl@3.0.2` mini nodes.
--
-- Builds `string` and `template_string` nodes carrying an optional `pattern`
-- field pointing to a `mini_pattern` node. Under the pinned grammar only
-- double-quoted strings and untagged template literals have that field;
-- single-quoted and protected strings are ordinary JavaScript strings. Specs
-- use `with_root` to replace `strdl.ts.root` with this fake, so no native
-- parser is needed in the required deterministic gate.
---@module 'tests.harness.cst_fake'

local M = {}

--- Build a string-node descriptor carrying a `mini_pattern` child.
---@param kind string `string` or `template_string`.
---@param sr number Start row.
---@param sc number Start byte column.
---@param er number End row.
---@param ec number End byte column.
---@return table Descriptor for a grammar-recognized mini string.
function M.mini(kind, sr, sc, er, ec)
  local pattern = {
    type = function() return 'mini_pattern' end,
    range = function() return sr, sc, er, ec end,
  }
  return { kind = kind, pattern = pattern }
end

--- Build a string-node descriptor without a `pattern` field.
---@return table Descriptor for an ordinary JavaScript string.
function M.plain()
  return { kind = 'string', pattern = nil }
end

--- Build a Tree-sitter-shaped root node from string descriptors.
---@param items table[] List of `{ kind = string, pattern = table|nil }`.
---@return table Fake root node in document order.
function M.root(items)
  local nodes = {}
  for _, item in ipairs(items) do
    local pattern = item.pattern
    nodes[#nodes + 1] = {
      type = function() return item.kind end,
      child_by_field_name = function(_, field)
        return field == 'pattern' and pattern or nil
      end,
      named_child_count = function() return pattern and 1 or 0 end,
      named_child = function(_, index) return index == 0 and pattern or nil end,
    }
  end
  return {
    type = function() return 'program' end,
    named_child_count = function() return #nodes end,
    named_child = function(_, index) return nodes[index + 1] end,
  }
end

--- Run `fn` while `strdl.ts.root` returns the supplied fake CST root.
---@param items table[] String descriptors for `M.root`.
---@param fn fun() Body to execute while the fake root is active.
---@return nil Nothing; the function restores `strdl.ts.root` on every path.
function M.with_root(items, fn)
  local ts = require('strdl.ts')
  local previous = ts.root
  ts.root = function() return M.root(items) end
  local ok, err = pcall(fn)
  ts.root = previous
  if not ok then
    error(err, 2)
  end
end

return M
