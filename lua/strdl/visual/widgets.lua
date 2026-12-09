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

local function parse_options(text)
  local options = {}
  if type(text) ~= 'string' then
    return options
  end
  local body = text:match('{([^}]*)}')
  if not body then
    return options
  end
  for key, raw in body:gmatch('([%w_]+)%s*:%s*([^,}]+)') do
    if #options >= 16 or #key == 0 or #key > 64 then
      break
    end
    local value = raw:gsub('^%s+', ''):gsub('%s+$', '')
    if value == 'true' then
      options[key] = true
    elseif value == 'false' then
      options[key] = false
    elseif tonumber(value) then
      options[key] = tonumber(value)
    else
      local quoted = quoted_value(value)
      if quoted then
        options[key] = quoted
      end
    end
  end
  return options
end

-- Text fallback: works without a parser and with older/partial code.
function M.text_detect(code)
  local calls = {}
  local row = 0
  for line in tostring(code or ''):gmatch('([^\n]*)\n?') do
    for position, name, body in line:gmatch('()(_%w+)%s*%(([^)]*)%)') do
      if M.GRAPHIC_METHODS[name] then
        local text = quoted_value(body) or quoted_value(line:sub(1, position - 1))
        if name == '_animate' and (not text or text == '') then
          text = 'animate'
        end
        if text and text ~= '' then
          calls[#calls + 1] = {
            name = name,
            text = text,
            row = row,
            col = math.max(0, position - 1),
            options = parse_options(body),
            source = 'text',
          }
        end
      end
    end
    row = row + 1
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
