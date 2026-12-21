--- Deterministic specs for the pure mini-notation node selector.
--
-- Uses fake Tree-sitter nodes so no parser, window or buffer is required.
-- The selector must refuse malformed selectors and absent nodes rather than
-- silently falling back to another eval scope.
---@module 'tests.unit.mini_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local mini = require('strdl.mini')

--- Build a fake named syntax node with Tree-sitter-shaped methods.
---@param kind string Node type.
---@param sr number Start row.
---@param sc number Start byte column.
---@param er number End row.
---@param ec number End byte column.
---@param children table[]|nil Named children.
---@return table Fake node.
---@private
local function node(kind, sr, sc, er, ec, children)
  local value = {
    kind = kind, sr = sr, sc = sc, er = er, ec = ec, children = children or {},
  }
  value.type = function() return value.kind end
  value.range = function() return value.sr, value.sc, value.er, value.ec end
  value.named_child_count = function() return #value.children end
  value.named_child = function(_, index) return value.children[index + 1] end
  return value
end

local first = node('mini_step', 0, 6, 0, 8)
local inner = node('mini_step', 0, 10, 0, 12)
local last = node('mini_step', 0, 13, 0, 15)
local subsequence = node('mini_subsequence', 0, 9, 0, 16, { inner, last })
local euclidean = node('mini_euclidean', 0, 17, 0, 22)
local sequence = node('mini_sequence', 0, 6, 0, 22, { first, subsequence, euclidean })
local tree = node('string', 0, 5, 0, 23, { sequence })

--- Build a deterministic text label for a fake node.
---@param value table Fake node.
---@return string Label carrying the node kind and start position.
---@private
local function text_of(value)
  return value.kind .. ':' .. tostring(value.sr) .. ':' .. tostring(value.sc)
end

test.run('mini selector finds steps and subsequences by kind', function()
  local step = mini.select(tree, { kind = 'step', index = 1 }, text_of)
  test.ok(step ~= nil, 'first step resolves')
  step = assert(step, 'step is available')
  test.eq(step.kind, 'mini_step', 'step kind recorded')
  test.eq(step.start_col, 6, 'step range starts at the first note')
  test.eq(step.end_col, 8, 'step range ends after the first note')
  test.eq(step.text, 'mini_step:0:6', 'text resolver result kept')

  local second = mini.select(tree, { kind = 'step', index = 2 }, text_of)
  test.eq(second and second.start_col, 10, 'second step is inside the subsequence')

  local sub = mini.select(tree, { kind = 'subsequence' }, text_of)
  test.ok(sub ~= nil and sub.kind == 'mini_subsequence', 'subsequence resolves')
  test.eq(sub and sub.start_col, 9, 'subsequence includes its brackets')

  local euclid = mini.select(tree, { kind = 'euclidean' }, text_of)
  test.eq(euclid and euclid.kind, 'mini_euclidean', 'euclidean node resolves')
end)

test.run('mini selector uses the narrowest node at a position', function()
  local inside = mini.select(tree, { row = 0, col = 11 }, text_of)
  test.ok(inside ~= nil, 'a node contains the position')
  test.eq(inside and inside.kind, 'mini_step', 'narrowest step wins')
  test.eq(inside and inside.start_col, 10, 'the containing step is selected')

  local outside = mini.select(tree, { row = 0, col = 4 }, text_of)
  test.eq(outside, nil, 'a position outside every mini node is refused')
end)

test.run('mini selector refuses malformed and absent selections', function()
  test.eq(mini.select(tree, { kind = 'unknown' }), nil, 'unknown kind is refused')
  test.eq(mini.select(tree, { index = 0 }), nil, 'zero index is refused')
  test.eq(mini.select(tree, { index = 1.5 }), nil, 'fractional index is refused')
  test.eq(mini.select(tree, { kind = 'step', index = 9 }), nil,
    'missing step index is refused')
  test.eq(mini.select({}, { kind = 'step' }), nil, 'a non-node root is refused')
end)

test.finish()
