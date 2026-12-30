--- Detection of Strudel inline graphics widgets in source code.
--
-- Recognises the exact graphics methods registered by the vendored Strudel
-- REPL (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`,
-- `_spectrum`) plus the plugin-specific `_animate`. Detection prefers the ABI
-- 15 `strudel` Tree-sitter parser and falls back to a whole-buffer text scan;
-- both paths share the allowlist and descriptor shape. No query files are
-- shipped and no buffer text is mutated.
---@module 'strdl.visual.widgets'

local M = {}

-- Exact inline graphics methods registered by the vendored Strudel REPL
-- (runtime-helper/public/vendor/@strudel/repl/dist/index-1NNF4L0p.js:46347).
-- Draw view names, Hydra, .color(), and other underscore calls are not graphics.
M.GRAPHIC_METHODS = {
  _pianoroll = true,
  _punchcard = true,
  _spiral = true,
  _scope = true,
  _pitchwheel = true,
  _spectrum = true,
  -- Plugin-specific extension: upstream Pattern.animate has no REPL block widget.
  _animate = true,
}

--- Extract the first single- or double-quoted value from a string.
---@param text any Candidate text.
---@return string|nil Unquoted contents, or nil when none is present.
---@private
local function quoted_value(text)
  if type(text) ~= 'string' then
    return nil
  end
  return text:match('"([^"]*)"') or text:match("'([^']*)'")
end

-- Scan past quoted strings so commas and brackets inside a value never split
-- the object or truncate a call's arguments.
--- Find a balanced delimiter pair, ignoring quoted content.
--
-- Scans from `first` for `open`, tracks nesting and skips escaped/quoted
-- characters, then returns the text between the matched delimiters and the
-- index just after the closing one.
---@param text string Source text.
---@param first number Index to start scanning from.
---@param open string Opening delimiter.
---@param close string Closing delimiter.
---@return string|nil Captured inner text, or nil when unbalanced.
---@return number|nil Index after the closing delimiter.
---@private
local function balanced(text, first, open, close)
  if type(text) ~= 'string' then
    return nil
  end
  local start = text:find(open, first, true)
  if not start then
    return nil
  end
  local depth, quote = 0, nil
  for i = start, #text do
    local ch = text:sub(i, i)
    if quote then
      if ch == '\\' then
        i = i + 1
      elseif ch == quote then
        quote = nil
      end
    elseif ch == '"' or ch == "'" then
      quote = ch
    elseif ch == open then
      depth = depth + 1
    elseif ch == close then
      depth = depth - 1
      if depth == 0 then
        return text:sub(start + 1, i - 1), i + 1
      end
    end
  end
  return nil
end

--- Split an options body on top-level commas.
--
-- Tracks bracket, brace and parenthesis depth plus quoted strings so
-- separators inside nested values never split an entry.
---@param body string Text inside an options object.
---@return string[] Parts ready for key/value parsing.
---@private
local function split_top_level(body)
  local parts, start, depth, quote = {}, 1, 0, nil
  for i = 1, #body do
    local ch = body:sub(i, i)
    if quote then
      if ch == '\\' then
        i = i + 1
      elseif ch == quote then
        quote = nil
      end
    elseif ch == '"' or ch == "'" then
      quote = ch
    elseif ch == '{' or ch == '[' or ch == '(' then
      depth = depth + 1
    elseif ch == '}' or ch == ']' or ch == ')' then
      depth = math.max(0, depth - 1)
    elseif ch == ',' and depth == 0 then
      parts[#parts + 1] = body:sub(start, i - 1)
      start = i + 1
    end
  end
  parts[#parts + 1] = body:sub(start)
  return parts
end

--- Parse a JavaScript-style options object into a Lua table.
--
-- Supports booleans, numbers and quoted strings; capped at 32 keys with keys
-- up to 64 characters. Malformed entries are ignored and a missing balanced
-- object yields an empty table.
---@param text string Source text containing a `{ ... }` object.
---@return table<string,boolean|number|string> Parsed options.
---@private
local function parse_options(text)
  local options = {}
  local body = balanced(text, 1, '{', '}')
  if not body then
    return options
  end
  for _, part in ipairs(split_top_level(body)) do
    local key, raw = part:match('^%s*([%w_]+)%s*:%s*(.-)%s*$')
    if #options >= 32 or not key or #key == 0 or #key > 64 then
      break
    end
    if key and raw then
      if raw == 'true' then
        options[key] = true
      elseif raw == 'false' then
        options[key] = false
      elseif tonumber(raw) then
        options[key] = tonumber(raw)
      else
        local quoted = quoted_value(raw)
        if quoted then
          options[key] = quoted
        end
      end
    end
  end
  return options
end

--- Build the sorted byte offsets of every line start in source text.
---@param code string Source text.
---@return number[] One-based byte offsets, one per line.
---@private
local function line_starts(code)
  local starts = { 1 }
  for index = 1, #code do
    if code:byte(index) == 10 then
      starts[#starts + 1] = index + 1
    end
  end
  return starts
end

--- Find the index of the line containing a byte position.
--
-- Binary search keeps repeated lookups logarithmic instead of rescanning the
-- source for every detected call.
---@param starts number[] Line starts from `line_starts`.
---@param position number One-based byte position in the source.
---@return number One-based index into `starts`.
---@private
local function line_index_at(starts, position)
  local low, high = 1, #starts
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    if starts[middle] <= position then
      low = middle
    else
      high = middle - 1
    end
  end
  return low
end

-- A formatter can split one chained call across lines. Walk back over chained
-- method lines so the quoted pattern earlier in the statement is still found.
--- Recover the start of a chained graphics call across formatter line breaks.
--
-- Walks back over chained method lines (leading '.') until a non-chain, blank
-- or comment line is reached, so a quoted pattern earlier in the statement can
-- still be found.
---@param code string Source text.
---@param position number Byte position of the graphics method.
---@param starts number[] Line starts from `line_starts`.
---@return string Text from the recovered statement start to `position`.
---@private
local function statement_prefix(code, position, starts)
  local start = starts[line_index_at(starts, position)]
  while start > 1 do
    local segment = code:sub(start, position - 1):match('^%s*(.-)%s*$')
    if not segment:match('^%.') then
      break
    end
    local previous = starts[line_index_at(starts, start - 1)]
    local line = code:sub(previous, start - 2):match('^%s*(.-)%s*$')
    if line == '' or line:sub(1, 2) == '//' or line:sub(1, 2) == '--' then
      break
    end
    start = previous
  end
  return code:sub(start, position - 1)
end

-- Text fallback: works without a parser and with older/partial code. Scanning
-- the whole buffer (not each physical line) keeps formatter-produced multi-line
-- graphics calls detectable with their original options and source row.
--- Blank out comments and quoted/template contents, preserving byte offsets.
---@param source string Source text to mask.
---@return string Same-length text with non-code regions replaced by spaces.
---@private
local function mask_non_code(source)
  local length = #source
  local out = {}
  local start = 1
  local pos = 1
  while pos <= length do
    local byte = source:byte(pos)
    local next_byte = pos < length and source:byte(pos + 1) or 0
    local span_end = nil
    local keep_newlines = false
    if (byte == 47 and (next_byte == 47 or next_byte == 42))
      or (byte == 45 and next_byte == 45) then
      if next_byte == 42 then
        local close = source:find('*/', pos + 2, true)
        span_end = close and close + 1 or length
        keep_newlines = true
      else
        local newline = source:find('\n', pos + 2, true)
        span_end = newline and newline - 1 or length
      end
    elseif byte == 34 or byte == 39 or byte == 96 then
      local scan = pos + 1
      while scan <= length do
        local current = source:byte(scan)
        if current == 92 then
          scan = scan + 2
        elseif current == byte then
          break
        else
          scan = scan + 1
        end
      end
      span_end = math.min(scan, length)
      keep_newlines = true
    end
    if span_end then
      out[#out + 1] = source:sub(start, pos - 1)
      local masked = source:sub(pos, span_end)
      out[#out + 1] = keep_newlines and masked:gsub('[^\n]', ' ')
        or (' '):rep(#masked)
      start = span_end + 1
      pos = span_end + 1
    else
      pos = pos + 1
    end
  end
  out[#out + 1] = source:sub(start)
  return table.concat(out)
end

--- Extract the pattern source from a receiver expression.
---
--- Prefers a double/single quoted string or a backtick template (with
--- substitutions removed), falling back to the receiver's leading identifier.
---@param text string Receiver or prefix text.
---@return string|nil Pattern source text.
---@private
local function pattern_text(text)
  if type(text) ~= 'string' or text == '' then
    return nil
  end
  local template = text:match('`([^`]*)`')
  if template then
    local cleaned = template:gsub('%$%b{}', ''):gsub('%s+', ' '):match('^%s*(.-)%s*$')
    return cleaned ~= '' and cleaned or nil
  end
  return quoted_value(text)
end

--- Detect graphics calls by scanning the whole source text.
--
-- Parser-independent fallback: finds allowlisted `_`-prefixed methods with a
-- balanced call body and a quoted pattern or a variable receiver, skipping
-- commented and string-embedded lines. Reports zero-based rows and columns;
-- `_animate` with no text defaults to 'animate'.
---@param code string|nil Source text to scan.
---@return table[] Call descriptors with `name`, `text`, `row`, `col`,
--   `options` and `source = 'text'`.
function M.text_detect(code)
  local source = tostring(code or '')
  local masked = mask_non_code(source)
  local starts = line_starts(source)
  local calls = {}
  local search = 1
  while true do
    local start, finish = source:find('(_%w+)', search)
    if not start then
      break
    end
    local name = source:sub(start, finish)
    local open = finish + 1
    while source:sub(open, open):match('%s') do
      open = open + 1
    end
    local body, after = nil, finish + 1
    if source:sub(open, open) == '(' then
      body, after = balanced(source, open, '(', ')')
    end
    local line_index = line_index_at(starts, start)
    local line_start = starts[line_index]
    if M.GRAPHIC_METHODS[name] and body and masked:sub(start, start) ~= ' ' then
      local prefix = statement_prefix(source, start, starts)
      local text = pattern_text(prefix) or pattern_text(body)
      if not text or text == '' then
        -- A variable-backed or chained call has no quoted pattern; the base
        -- identifier still identifies it so it can receive its own frame.
        text = prefix:match('^%s*([%w_]+)%s*%.')
          or prefix:match('([%w_]+)%s*%.%s*$')
          or prefix:match('^%s*([%w_]+)')
      end
      if name == '_animate' and (not text or text == '') then
        text = 'animate'
      end
      if text and text ~= '' then
        calls[#calls + 1] = {
          name = name,
          text = text,
          row = line_index - 1,
          col = math.max(0, start - line_start),
          options = parse_options(body),
          source = 'text',
        }
      end
    end
    search = after or finish + 1
  end
  return calls
end

--- Safely read the text of a Tree-sitter node.
---@param node userdata|nil Tree-sitter node.
---@param code string Source text backing the node.
---@return string Node text, or '' when unavailable.
---@private
local function node_text(node, code)
  if not node then
    return ''
  end
  local ok, text = pcall(vim.treesitter.get_node_text, node, code)
  return ok and text or ''
end

--- Parse the options object of a Tree-sitter call node.
---@param node userdata|nil Arguments node.
---@param code string Source text backing the node.
---@return table<string,boolean|number|string> Parsed options.
---@private
local function options_from_node(node, code)
  if not node then
    return {}
  end
  return parse_options(node_text(node, code))
end

-- ABI 15 parser path: call_expression nodes with a member_expression callee.
-- No new query files are shipped; this uses node types only.
--- Detect graphics calls with the pinned `strudel` Tree-sitter parser.
--
-- Uses node types only (a `call_expression` with a `member_expression` callee),
-- so no query files are required. Returns a reason string for invalid code or
-- an unavailable/failing parser, and 'no_widgets' when nothing matched.
---@param code string Source text.
---@return table[]|nil Call descriptors, or nil on failure/no match.
---@return string|nil Reason: 'invalid_code', 'parser_unavailable',
--   'parse_failed' or 'no_widgets'.
---@note Side effect: creates an in-memory string parser; buffers are untouched.
function M.parser_detect(code)
  if type(code) ~= 'string' or code == '' then
    return nil, 'invalid_code'
  end
  if type(vim.treesitter.get_string_parser) ~= 'function' then
    return nil, 'parser_unavailable'
  end
  local ok, parser = pcall(vim.treesitter.get_string_parser, code, 'strudel')
  if not ok or not parser then
    return nil, 'parser_unavailable'
  end
  local parsed_ok, trees = pcall(function()
    return parser:parse()
  end)
  if not parsed_ok or not trees or not trees[1] then
    return nil, 'parse_failed'
  end

  local calls = {}
  --- Recursively collect graphics call descriptors from parse tree nodes.
  --
  -- Visits every child of `node` and emits a descriptor for allowlisted
  -- graphics methods whose callee has a quoted receiver/argument or a variable
  -- receiver, anchored at the call's end row where REPL block widgets sit.
  --- Tree-sitter node surface used by the graphics capture walk.
  ---@class strdl.TsNode
  ---@field type fun(self: strdl.TsNode): string
  ---@field field fun(self: strdl.TsNode, name: string): strdl.TsNode[]
  ---@field range fun(self: strdl.TsNode): integer, integer, integer, integer
  ---@field iter_children fun(self: strdl.TsNode): function

  ---@param node userdata Tree-sitter node to walk.
  ---@note Side effect: appends descriptors to the enclosing `calls` table.
  ---@private
  local function walk(node)
    local n = node ---@type strdl.TsNode
    if n:type() == 'call_expression' then
      local callee = n:field('function')[1]
      if callee and callee:type() == 'member_expression' then
        local property = callee:field('property')[1]
        local name = node_text(property, code)
        if M.GRAPHIC_METHODS[name] then
          local receiver = node_text(callee:field('object')[1], code)
          local text = pattern_text(receiver) or receiver
          if name == '_animate' and (not text or text == '') then
            text = 'animate'
          end
          if text and text ~= '' then
            local start_row, start_col, end_row, end_col = n:range()
            calls[#calls + 1] = {
              name = name,
              text = text,
              -- REPL block widgets sit after the expression, at its end.
              row = end_row,
              col = start_col,
              end_row = end_row,
              end_col = end_col,
              options = options_from_node(n:field('arguments')[1], code),
              source_range = {
                start_row = start_row, start_col = start_col,
                ['end'] = { row = end_row, col = end_col },
              },
              source = 'parser',
            }
          end
        end
      end
    end
    for child in n:iter_children() do
      walk(child)
    end
  end
  walk(trees[1]:root())
  if #calls == 0 then
    return nil, 'no_widgets'
  end
  return calls
end

-- Parser first, text fallback second. Both paths use the same allowlist and
-- produce the same descriptor shape.
--- Detect graphics widgets, preferring the parser over the text fallback.
--
-- Returns parser results with source 'parser' when available; otherwise falls
-- back to `text_detect`. Both paths share the allowlist and descriptor shape.
---@param code string|nil Source text.
---@return table[] Call descriptors, possibly empty.
---@return string Detection source or failure reason.
---@see strdl.visual.widgets.parser_detect
---@see strdl.visual.widgets.text_detect
function M.detect(code)
  local calls, err = M.parser_detect(code)
  if calls and #calls > 0 then
    return calls, 'parser'
  end
  return M.text_detect(code), err or 'text'
end

--- Cache of whole-buffer text detections keyed by buffer and `changedtick`.
--- Bounded by removing stale entries when more than `MAX_BUFFER_CACHE` buffers
--- are tracked; invalid buffers are always re-read.
---@type table<bufnr, {tick: integer, calls: table[], detector: fun(code: string): table[], string}>
local buffer_cache = {}
local MAX_BUFFER_CACHE = 16

--- Detect widget calls in a buffer with `changedtick` caching.
--
-- Frame reflows and eval completion can run many times without buffer edits;
-- this reuses the previous detection until `changedtick` changes. Returns an
-- empty list for invalid buffers. `detect_fn` selects the parser-first or
-- text-only detector.
---@param bufnr bufnr Target buffer.
---@param detect_fn fun(code: string): table[], string Detector to cache.
---@return table[] Call descriptors with `name`, `text`, `row`, `col`, `options`.
---@private
local function cached_detect(bufnr, detect_fn)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return {}
  end
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  local cached = buffer_cache[bufnr]
  if cached and cached.tick == tick and cached.detector == detect_fn then
    return cached.calls
  end
  if vim.tbl_count(buffer_cache) >= MAX_BUFFER_CACHE then
    for key, entry in pairs(buffer_cache) do
      if not vim.api.nvim_buf_is_valid(key) or entry.tick ~= tick then
        buffer_cache[key] = nil
      end
    end
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local calls = detect_fn(table.concat(lines, '\n'))
  buffer_cache[bufnr] = { tick = tick, calls = calls, detector = detect_fn }
  return calls
end

--- Detect widget calls in a buffer via the parser-first detector, cached.
---@param bufnr bufnr Target buffer.
---@return table[] Call descriptors.
function M.buffer_detect(bufnr)
  return cached_detect(bufnr, M.detect)
end

--- Detect widget calls in a buffer via the text fallback, cached.
---
--- Used for per-call occurrence indices so they match the helper's text-based
--- `widget_key` suffixes.
---@param bufnr bufnr Target buffer.
---@return table[] Call descriptors.
function M.buffer_calls(bufnr)
  return cached_detect(bufnr, M.text_detect)
end

return M
