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

local function quoted_value(text)
  if type(text) ~= 'string' then
    return nil
  end
  return text:match('"([^"]*)"') or text:match("'([^']*)'")
end

-- Scan past quoted strings so commas and brackets inside a value never split
-- the object or truncate a call's arguments.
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

local function line_start_at(code, position)
  for index = position - 1, 1, -1 do
    if code:sub(index, index) == '\n' then
      return index + 1
    end
  end
  return 1
end

-- A formatter can split one chained call across lines. Walk back over chained
-- method lines so the quoted pattern earlier in the statement is still found.
local function statement_prefix(code, position)
  local start = line_start_at(code, position)
  while start > 1 do
    local segment = code:sub(start, position - 1):match('^%s*(.-)%s*$')
    if not segment:match('^%.') then
      break
    end
    local previous = line_start_at(code, start - 1)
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
function M.text_detect(code)
  local source = tostring(code or '')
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
    local before = source:sub(line_start_at(source, start), start - 1)
    local commented = before:find('//', 1, true) or before:find('--', 1, true)
    if M.GRAPHIC_METHODS[name] and body and not commented then
      local text = quoted_value(body) or quoted_value(statement_prefix(source, start))
      if name == '_animate' and (not text or text == '') then
        text = 'animate'
      end
      if text and text ~= '' then
        local _, rows = source:sub(1, start - 1):gsub('\n', '\n')
        calls[#calls + 1] = {
          name = name,
          text = text,
          row = rows,
          col = math.max(0, start - line_start_at(source, start)),
          options = parse_options(body),
          source = 'text',
        }
      end
    end
    search = after or finish + 1
  end
  return calls
end

local function node_text(node, code)
  if not node then
    return ''
  end
  local ok, text = pcall(vim.treesitter.get_node_text, node, code)
  return ok and text or ''
end

local function options_from_node(node, code)
  if not node then
    return {}
  end
  return parse_options(node_text(node, code))
end

-- ABI 15 parser path: call_expression nodes with a member_expression callee.
-- No new query files are shipped; this uses node types only.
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
  local function walk(node)
    if node:type() == 'call_expression' then
      local callee = node:field('function')[1]
      if callee and callee:type() == 'member_expression' then
        local property = callee:field('property')[1]
        local name = node_text(property, code)
        if M.GRAPHIC_METHODS[name] then
          local receiver = node_text(callee:field('object')[1], code)
          local text = quoted_value(receiver) or quoted_value(node_text(node, code))
          if name == '_animate' and (not text or text == '') then
            text = 'animate'
          end
          if text and text ~= '' then
            local start_row, start_col, end_row, end_col = node:range()
            calls[#calls + 1] = {
              name = name,
              text = text,
              -- REPL block widgets sit after the expression, at its end.
              row = end_row,
              col = start_col,
              end_row = end_row,
              end_col = end_col,
              options = options_from_node(node:field('arguments')[1], code),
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
    for child in node:iter_children() do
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
function M.detect(code)
  local calls, err = M.parser_detect(code)
  if calls and #calls > 0 then
    return calls, 'parser'
  end
  return M.text_detect(code), err or 'text'
end

return M
