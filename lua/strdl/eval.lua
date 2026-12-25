--- Evaluation engine for strdl.nvim.
--
-- Resolves an explicit buffer and scope, composes code (the whole buffer or a
-- fragment with optional definitions/full context), enforces size and parse
-- safety limits, then dispatches to a runtime session's `evaluate` transport.
-- Owns bounded evaluation history, debounced auto-eval and save-eval autocmds,
-- `StrdlEvalPre`/`StrdlEvalPost` events and visual eval marks. There is no
-- hidden synced buffer: callers pass a `bufnr`, and an omitted scope evaluates
-- the whole `buffer`.
---@module 'strdl.eval'

local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local ts = require('strdl.ts')
local mini = require('strdl.mini')
local ui = require('strdl.ui')
local events = require('strdl.events')
local perf = require('strdl.perf')
local notify = require('strdl.notify')

local AUTOGROUP = 'strdl_eval_auto'
local SCOPES = {
  auto = true, buffer = true, node = true, line = true, selection = true, mini = true,
}
local FRAGMENT_CONTEXTS = { none = true, definitions = true, full = true }
local MEANINGFUL_NODES = {
  expression_statement = true,
  variable_declaration = true,
  variable_declarator = true,
  function_declaration = true,
  import_declaration = true,
  export_declaration = true,
  labeled_statement = true,
  call_expression = true,
  assignment_expression = true,
  binary_expression = true,
  unary_expression = true,
  conditional_expression = true,
  await_expression = true,
  new_expression = true,
}

local history = {}
local auto_eval_enabled = false
local save_eval_enabled = false
local auto_timer = nil
local autocmds_ready = false

--- Resolve the effective configuration table.
--
-- Returns the live config from `strdl.config.get()`, or canonical defaults
-- when no configuration has been set yet.
---@return table The active configuration or the plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Build a structured evaluation error.
--
-- Produces the `(code, message, retryable)` table relayed through eval
-- callbacks, emitted in events and recorded in history.
---@param code string Machine-readable error code.
---@param message string Human-readable message for notifications and logs.
---@param retryable boolean|nil Whether the caller may retry; defaults to false.
---@return table An error table with a boolean `retryable` field.
---@private
local function eval_error(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

--- Emit a Strudel user event and record the emission.
--
-- Forwards to `strdl.events.emit` and records a `user_emitted` performance
-- event; the emitted data is returned unchanged.
---@param name string Event name.
---@param payload table|nil Event payload.
---@return any The emitted event data.
---@private
local function emit(name, payload)
  local data = events.emit(name, payload)
  perf.record_event('user_emitted')
  return data
end

--- Log an evaluation message to a runtime session when available.
--
-- No-op when the session is nil or does not implement `log`.
---@param session any Runtime session, may be nil.
---@param level string Log level consumed by the session.
---@param message string Log message.
---@param data table|nil Structured context attached to the log entry.
---@return nil
---@private
local function log(session, level, message, data)
  if session and type(session.log) == 'function' then
    session:log(level, message, data)
  end
end

--- Show a non-modal Strudel warning notification.
---@param message string Warning text.
---@return nil
---@note Emits a `vim.notify` warning titled `strdl.nvim`.
---@private
local function notify_warn(message)
  vim.notify(message, vim.log.levels.WARN, { title = 'strdl.nvim' })
end

--- Return a millisecond timestamp for latency measurement.
--
-- Uses `vim.loop.now()` when available, falling back to `os.clock() * 1000`.
---@return number Timestamp in milliseconds.
---@private
local function now_ms()
  return vim.loop and vim.loop.now() or (os.clock() * 1000)
end

--- Validate that a buffer number refers to a live buffer.
---@param bufnr bufnr|nil Candidate buffer number; nil and invalid buffers are rejected.
---@return bufnr|nil The validated buffer number on success.
---@return table|nil An `invalid_bufnr` error table on failure.
---@private
local function validate_bufnr(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, eval_error('invalid_bufnr', 'eval requires a valid bufnr', false)
  end
  return bufnr, nil
end

--- Build a zero-based range covering the entire buffer.
---@param bufnr bufnr Valid buffer number.
---@return table A range starting at row/col 0 and ending at the line count.
---@private
local function whole_range(bufnr)
  return {
    start_row = 0,
    start_col = 0,
    end_row = vim.api.nvim_buf_line_count(bufnr),
    end_col = 0,
  }
end

--- Build a zero-based range for the cursor's line in a buffer.
--
-- Uses the first window displaying the buffer, or row 0 when no window shows
-- it. Evaluates the full line, from column 0 to the line length.
---@param bufnr bufnr Valid buffer number.
---@return table A single-line range; `end_col` is the line length.
---@private
local function line_range(bufnr)
  local row
  local win = vim.fn.win_findbuf(bufnr)[1]
  if win then
    row = vim.api.nvim_win_get_cursor(win)[1] - 1
  else
    row = 0
  end
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, true)[1] or ''
  return { start_row = row, start_col = 0, end_row = row, end_col = #line }
end

--- Extend a zero-based byte column to the end of its UTF-8 character.
---@param bufnr bufnr Valid buffer number.
---@param row number Zero-based row to inspect.
---@param col number Zero-based byte column inside `row`.
---@return number Exclusive byte column clamped to the line length.
---@private
local function selection_char_end(bufnr, row, col)
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, true)[1] or ''
  if col >= #line then
    return #line
  end
  local extra = vim.str_utf_end and vim.str_utf_end(line, col + 1) or 0
  return math.min(#line, col + 1 + (extra or 0))
end

--- Build a zero-based range from the buffer's visual `<`/`>` marks.
--
-- Converts Neovim's 1-based mark rows to zero-based rows, treats row 0 as no
-- selection, extends the end column to a UTF-8 character boundary, and honours
-- linewise `MAXCOL` marks. Returns nil when marks are missing, degenerate,
-- out of order, or beyond the buffer length.
---@param bufnr bufnr Valid buffer number.
---@return table|nil The selection range, or nil when no valid selection exists.
---@private
local function selection_range(bufnr)
  local start_mark = vim.api.nvim_buf_get_mark(bufnr, '<')
  local end_mark = vim.api.nvim_buf_get_mark(bufnr, '>')
  if not start_mark or not end_mark or start_mark[1] == 0 or end_mark[1] == 0 then
    return nil
  end

  local start_row, start_col = start_mark[1] - 1, start_mark[2]
  local end_row, end_col = end_mark[1] - 1, end_mark[2]
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  if start_row < 0 or end_row < start_row or end_row >= line_count then
    return nil
  end

  if end_col >= vim.v.maxcol then
    return {
      start_row = start_row,
      start_col = start_col,
      end_row = end_row + 1,
      end_col = 0,
    }
  end
  end_col = selection_char_end(bufnr, end_row, end_col)
  if end_row == start_row and end_col <= start_col then
    return nil
  end

  return {
    start_row = start_row,
    start_col = start_col,
    end_row = end_row,
    end_col = end_col,
  }
end

--- Safely read a Treesitter node's type name.
--
-- Guards against non-node values and errors from `node:type()`.
---@param node any Candidate Treesitter node.
---@return string|nil The node type, or nil when unavailable.
---@private
local function node_info(node)
  if type(node) ~= 'table' and type(node) ~= 'userdata' then
    return nil
  end
  local ok, node_type = pcall(function()
    return node:type()
  end)
  if ok and type(node_type) == 'string' then
    return node_type
  end
  return nil
end

--- Safely read a Treesitter node's parent.
--
-- Guards against missing `parent` methods and errors from `node:parent()`.
---@param node any Candidate Treesitter node.
---@return any|nil The parent node, or nil when unavailable.
---@private
local function parent_node(node)
  if type(node.parent) ~= 'function' then
    return nil
  end
  local ok, parent = pcall(node.parent, node)
  if ok and parent then
    return parent
  end
  return nil
end

--- Resolve the Treesitter node at the cursor into an eval range.
--
-- Walks up from the cursor node to the nearest meaningful statement or
-- expression (up to 32 levels), extends to an enclosing `$label:` statement,
-- and reads the node text. Exported as `M.node_range` for shared use by the
-- editor engine.
---@param bufnr bufnr Valid buffer number.
---@return table|nil A range with `text`, or nil when no node/range is available.
---@see strdl.eval.node_range
---@private
local function node_range(bufnr)
  local node = ts.node_at_cursor(bufnr)
  if not node then
    return nil
  end

  local STATEMENT_NODES = {
    expression_statement = true,
    labeled_statement = true,
    variable_declaration = true,
    import_declaration = true,
    export_declaration = true,
    function_declaration = true,
  }
  local chosen = node
  local fallback = nil
  for _ = 1, 32 do
    local node_type = node_info(chosen)
    if not node_type or node_type == 'source_file' then
      break
    end
    if STATEMENT_NODES[node_type] then
      break
    end
    if MEANINGFUL_NODES[node_type] and not fallback then
      fallback = chosen
    end
    local parent = parent_node(chosen)
    if not parent then
      break
    end
    chosen = parent
  end
  local statement_type = node_info(chosen)
  if statement_type == 'source_file' or not statement_type then
    chosen = fallback
    if not chosen then
      return nil
    end
  end

  local candidate = parent_node(chosen)
  for _ = 1, 32 do
    if not candidate then
      break
    end
    local candidate_type = node_info(candidate)
    if not candidate_type or candidate_type == 'source_file' then
      break
    end
    if candidate_type == 'labeled_statement' then
      chosen = candidate
      break
    end
    candidate = parent_node(candidate)
  end

  local range_ok, sr, sc, er, ec = pcall(function()
    if vim.treesitter.get_node_range then
      return vim.treesitter.get_node_range(chosen)
    end
    return chosen:range()
  end)
  if not range_ok or type(sr) ~= 'number' then
    return nil
  end

  local text
  if vim.treesitter.get_node_text then
    local text_ok, value = pcall(vim.treesitter.get_node_text, chosen, bufnr)
    if text_ok and type(value) == 'string' then
      text = value
    end
  end

  return {
    start_row = sr,
    start_col = sc,
    end_row = er,
    end_col = ec,
    text = text,
  }
end

-- Shared structural range lookup; the editor engine reuses it instead of
-- building a second syntax-aware range finder.
M.node_range = node_range

--- Resolve a mini-notation node range for an explicit buffer.
---
--- Selects `mini_step`, `mini_subsequence` or `mini_euclidean` nodes through the
--- shared pure selector. No query file is added and no buffer text is changed.
---@param opts table|nil Options: `bufnr`, `kind`, `index`, `row` and `col`.
---@return table|nil Descriptor with `kind`, range fields and node `text`.
function M.mini_range(opts)
  local options = type(opts) == 'table' and opts or {}
  local bufnr = options.bufnr or vim.api.nvim_get_current_buf()
  local root = ts.root(bufnr)
  if not root then
    return nil
  end
  return mini.select(root, options, function(node)
    if type(vim.treesitter.get_node_text) ~= 'function' then
      return nil
    end
    local ok, value = pcall(vim.treesitter.get_node_text, node, bufnr)
    return ok and type(value) == 'string' and value or nil
  end)
end

--- Extract the source text covered by a zero-based half-open range.
--
-- Handles single-line and multi-line ranges, trimming the start and end columns
-- on every line. Returns an empty string when the range selects no lines.
---@param bufnr bufnr Valid buffer number.
---@param range table Range with `start_row`, `start_col`, `end_row`, `end_col`.
---@return string The code text for the range.
---@private
local function code_from_range(bufnr, range)
  local end_col = range.end_col or 0
  local fetch_end = range.end_row + (end_col > 0 and 1 or 0)
  local lines = vim.api.nvim_buf_get_lines(bufnr, range.start_row, fetch_end, true)
  if #lines == 0 then
    return ''
  end

  local start_col = range.start_col or 0
  if range.end_row == range.start_row then
    return (lines[1] or ''):sub(start_col + 1, end_col)
  end
  if start_col > 0 then
    lines[1] = (lines[1] or ''):sub(start_col + 1)
  end
  if end_col > 0 then
    lines[#lines] = (lines[#lines] or ''):sub(1, end_col)
  end
  return table.concat(lines, '\n')
end

--- Resolve an eval scope option to a scope name and source range.
--
-- Defaults to `buffer` (the whole buffer). `selection` and `node` fall back to
-- `line` when no selection or node is available; `mini` targets a mini node and
-- refuses with `mini_invalid` or `mini_unavailable` rather than falling back;
-- `auto` prefers a selection, then a node, then the cursor line. Unknown scopes
-- produce an `invalid_scope` error rather than evaluating.
---@param opts table Evaluation options; `scope` selects the mode.
---@param bufnr bufnr Valid buffer number.
---@return string|nil Resolved concrete scope (`auto` resolves to a concrete scope).
---@return table|nil Resolved source range.
---@return table|nil An `invalid_scope` error table.
---@note With no explicit scope, the whole `buffer` is evaluated.
---@private
local function resolve_scope(opts, bufnr)
  local scope = opts.scope or 'buffer'
  if not SCOPES[scope] then
    return nil, nil, eval_error('invalid_scope', 'Unknown eval scope: ' .. tostring(scope), false)
  end

  if scope == 'buffer' then
    return 'buffer', whole_range(bufnr), nil
  end
  if scope == 'mini' then
    if opts.mini ~= nil and type(opts.mini) ~= 'table' then
      return nil, nil, eval_error('mini_invalid', 'Mini selector must be a table.', false)
    end
    local selector = type(opts.mini) == 'table' and opts.mini or {}
    local ranged = M.mini_range({
      bufnr = bufnr,
      kind = selector.kind,
      index = selector.index,
      row = selector.row,
      col = selector.col,
    })
    if not ranged then
      return nil, nil, eval_error('mini_unavailable',
        'No matching mini step or subsequence at the requested position.', false)
    end
    return 'mini', ranged, nil
  end
  if scope == 'line' then
    return 'line', line_range(bufnr), nil
  end
  if scope == 'selection' then
    local selected = selection_range(bufnr)
    if selected then
      return 'selection', selected, nil
    end
    return 'line', line_range(bufnr), nil
  end
  if scope == 'node' then
    local ranged = node_range(bufnr)
    if ranged then
      return 'node', ranged, nil
    end
    return 'line', line_range(bufnr), nil
  end

  local selected = selection_range(bufnr)
  if selected then
    return 'selection', selected, nil
  end
  local ranged = node_range(bufnr)
  if ranged then
    return 'node', ranged, nil
  end
  return 'line', line_range(bufnr), nil
end

--- Detect a top-level Strudel definition line heuristically.
--
-- Fallback used only when the Tree-sitter parser is unavailable; matches
-- unindented `import`, `const`, `let`, `var` and named `function` declarations.
---@param line string A single buffer line.
---@return boolean True when the line looks like a definitions line.
---@private
local function definition_line(line)
  if line:match('^%s') then
    return false
  end
  return line:match('^import%s') ~= nil
    or line:match('^const%s') ~= nil
    or line:match('^let%s') ~= nil
    or line:match('^var%s') ~= nil
    or line:match('^function%s+[%w_$]+%s*%(') ~= nil
end

--- Detect a Strudel `$label:` pattern line.
---@param line string A single buffer line.
---@return boolean True when the line starts with a `$name:` label.
---@private
local function is_label_line(line)
  return line:match('^%s*[$][%w_$]*:') ~= nil
end

local DECLARATION_NODES = {
  import_declaration = true,
  export_declaration = true,
  variable_declaration = true,
  function_declaration = true,
}

--- Collect lines belonging to top-level declarations in a buffer.
---
--- Uses the pinned Tree-sitter parser so multi-line imports, multi-declarator
--- statements and function bodies are kept intact. Falls back to the line
--- heuristic when no parser is ready.
---@param bufnr bufnr Valid buffer number.
---@param lines string[] Full buffer lines.
---@return table<string,boolean> Set of definition lines.
---@private
local function definition_lines(bufnr, lines)
  local result = {}
  local root = ts.root(bufnr)
  if not root or type(root.named_child_count) ~= 'function' then
    for _, line in ipairs(lines) do
      if definition_line(line) then
        result[line] = true
      end
    end
    return result
  end
  for index = 0, root:named_child_count() - 1 do
    local child = root:named_child(index)
    if child and DECLARATION_NODES[node_info(child) or ''] then
      local ok, sr, _, er, ec = pcall(function()
        return child:range()
      end)
      if ok and type(sr) == 'number' and type(er) == 'number' then
        local last = er > sr and (ec == 0 and er - 1 or er) or sr
        for row = sr, math.min(last, #lines - 1) do
          local line = lines[row + 1]
          if line then
            result[line] = true
          end
        end
      end
    end
  end
  return result
end

--- Append target code and its preceding label line exactly once.
--
-- Uses `seen` to deduplicate. A labelled fragment also includes the preceding
-- `$label:` line so the fragment stays consistent when replayed.
---@param parts string[] Accumulator of code lines.
---@param seen table<string,boolean> Set of lines already appended.
---@param lines string[] Full buffer lines, used to find a preceding label.
---@param target string Code to append; empty targets are ignored.
---@param range table|nil Source range of the target.
---@return nil
---@private
local function append_target(parts, seen, lines, target, range)
  if target == '' then
    return
  end

  local starts_with_label = is_label_line(target)
  if not starts_with_label and range and range.start_row and range.start_row > 0 then
    local previous = lines[range.start_row]
    if previous and is_label_line(previous) and not seen[previous] then
      seen[previous] = true
      parts[#parts + 1] = previous
    end
  end
  for _, line in ipairs(vim.split(target, '\n', { plain = true })) do
    if not seen[line] then
      seen[line] = true
      parts[#parts + 1] = line
    end
  end
end

--- Compose the code string dispatched to the runtime.
--
-- `buffer` scope returns the whole buffer verbatim. Fragments use the requested
-- `fragment_context`: `none` sends only the target, `definitions` prepends
-- top-level declarations, and `full` prepends every buffer line. Unknown
-- contexts fall back to `definitions`.
---@param opts table Options; `fragment_context` overrides configuration.
---@param bufnr bufnr Valid buffer number.
---@param scope string Resolved scope name.
---@param range table Resolved source range.
---@param direct_text string|nil Pre-read text for a node, when available.
---@return string The composed code.
---@return string Either `buffer` or `fragment`, describing the composition.
---@private
local function compose(opts, bufnr, scope, range, direct_text)
  local lines = nil
  --- Read the full buffer only when the selected composition context needs it.
  ---@return string[] Full buffer lines.
  ---@private
  local function buffer_lines()
    lines = lines or vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
    return lines
  end
  if scope == 'buffer' then
    return table.concat(buffer_lines(), '\n'), 'buffer'
  end

  local target = direct_text
  if not target or target == '' then
    target = code_from_range(bufnr, range)
  end

  local context = opts.fragment_context or cfg().runtime.eval.fragment_context or 'definitions'
  if not FRAGMENT_CONTEXTS[context] then
    context = 'definitions'
  end
  if context == 'none' then
    return target, 'fragment'
  end
  lines = buffer_lines()

  local seen = {}
  local parts = {}
  if context == 'full' then
    for _, line in ipairs(lines) do
      parts[#parts + 1] = line
      seen[line] = true
    end
    append_target(parts, seen, lines, target, range)
    return table.concat(parts, '\n'), 'fragment'
  end

  local definitions = definition_lines(bufnr, lines)
  for _, line in ipairs(lines) do
    if definitions[line] and not seen[line] then
      seen[line] = true
      parts[#parts + 1] = line
    end
  end
  append_target(parts, seen, lines, target, range)
  return table.concat(parts, '\n'), 'fragment'
end

--- Check that code has balanced quotes, comments and delimiters.
--
-- Scans for unterminated strings/templates, unterminated block comments and
-- mismatched brackets without invoking a full parser.
---@param code string Code to inspect.
---@return boolean False when the code is structurally unbalanced.
---@private
local REGEX_PREV_CHAR = {
  ['('] = true, ['='] = true, [','] = true, [':'] = true, ['['] = true,
  ['!'] = true, ['?'] = true, [';'] = true, ['{'] = true, ['+'] = true,
  ['-'] = true, ['*'] = true, ['%'] = true, ['&'] = true, ['|'] = true,
  ['<'] = true, ['>'] = true, ['~'] = true, ['^'] = true,
}

--- Find the end of a JavaScript regular expression literal starting at `/`.
---@param code string Code to inspect.
---@param index number One-based index of the opening `/`.
---@return number|nil Index just past the closing `/` and flags, or nil.
---@private
local function regex_end(code, index)
  local in_class = false
  local escaped = false
  local cursor = index + 1
  while cursor <= #code do
    local char = code:sub(cursor, cursor)
    if char == '\n' then
      return nil
    elseif escaped then
      escaped = false
    elseif char == '\\' then
      escaped = true
    elseif char == '[' then
      in_class = true
    elseif char == ']' then
      in_class = false
    elseif char == '/' and not in_class then
      cursor = cursor + 1
      while cursor <= #code and code:sub(cursor, cursor):match('[a-z]') do
        cursor = cursor + 1
      end
      return cursor
    end
    cursor = cursor + 1
  end
  return nil
end

--- Test whether a `/` begins a regex literal rather than division.
---@param code string Code to inspect.
---@param index number One-based index of the `/`.
---@return boolean True when the preceding significant character allows a regex.
---@private
local function starts_regex(code, index)
  for pos = index - 1, 1, -1 do
    local char = code:sub(pos, pos)
    if not char:match('%s') then
      return REGEX_PREV_CHAR[char] == true
    end
  end
  return false
end

--- Check that code has balanced quotes, comments and delimiters.
--
-- Scans for unterminated strings/templates, unterminated block comments,
-- regex literals and mismatched brackets without invoking a full parser.
---@param code string Code to inspect.
---@return boolean False when the code is structurally unbalanced.
---@private
local function structurally_safe(code)
  local stack = {}
  local quote = nil
  local escaped = false
  local index = 1

  while index <= #code do
    local char = code:sub(index, index)
    local next_char = code:sub(index + 1, index + 1)

    if quote then
      if escaped then
        escaped = false
      elseif char == '\\' then
        escaped = true
      elseif char == quote then
        quote = nil
      end
      index = index + 1
    elseif (char == '/' and next_char == '/') or (char == '-' and next_char == '-') then
      while index <= #code and code:sub(index, index) ~= '\n' do
        index = index + 1
      end
    elseif char == '/' and next_char == '*' then
      local close = code:find('*/', index + 2, true)
      if not close then
        return false
      end
      index = close + 2
    elseif char == '/' and starts_regex(code, index) then
      local close = regex_end(code, index)
      if not close then
        return false
      end
      index = close
    elseif char == '"' or char == "'" or char == '`' then
      quote = char
      index = index + 1
    elseif char == '(' or char == '[' or char == '{' then
      stack[#stack + 1] = char
      index = index + 1
    elseif char == ')' or char == ']' or char == '}' then
      local expected = ({ [')'] = '(', [']'] = '[', ['}'] = '{' })[char]
      if stack[#stack] ~= expected then
        return false
      end
      stack[#stack] = nil
      index = index + 1
    else
      index = index + 1
    end
  end

  return quote == nil and #stack == 0
end

--- Detect syntax that Acorn/krill accept but pinned parser 2.2.1 cannot parse.
---
--- The LSP suppresses mini-internal tree-sitter errors and documents `%` and
--- `??` as upstream parser gaps. Mirror that conservatism here so valid
--- Strudel/ES2022 syntax never triggers a false `parse_unsafe` refusal.
---@param code string Code to inspect.
---@return boolean True when a known upstream grammar gap is present.
---@private
local function known_parser_gap(code)
  for index = 1, #code do
    if code:byte(index) > 127 then
      return true
    end
  end
  if code:find('%.%.') or code:find('%?%?') or code:find('%?%.')
    or code:find('&&') or code:find('%||') or code:find('[^%w]%%[^%w]') then
    return true
  end
  if code:find('["`][^"`]*![^"`]*["`]') or code:find('["`][^"`]*%-%d') then
    return true
  end
  if code:find('/%[') or code:find('/%^') then
    return true
  end
  return false
end

--- Check whether code passes the parse safety gate.
--
-- Runs `structurally_safe` first, then a best-effort Treesitter parse when a
-- `strudel` string parser is available. Real userdata roots are accepted;
-- upstream grammar gaps are tolerated so valid syntax is not refused.
---@param code string Code to inspect.
---@return boolean True when no parse error was found or no parser was available.
---@note This is a safety hint only; semantic behaviour comes from the LSP.
---@private
local function parse_ok(code)
  if not structurally_safe(code) then
    return false
  end

  local ok, parser = pcall(vim.treesitter.get_string_parser, code, 'strudel')
  if not ok or not parser then
    return true
  end

  local parsed_ok, trees = pcall(function()
    return parser:parse()
  end)
  if not parsed_ok or not trees or not trees[1] then
    return true
  end

  local tree_ok, root = pcall(function()
    return trees[1]:root()
  end)
  if not tree_ok or (type(root) ~= 'table' and type(root) ~= 'userdata')
    or type(root.has_error) ~= 'function' then
    return true
  end
  if root:has_error() == false then
    return true
  end
  return known_parser_gap(code)
end

--- Enforce configured evaluation safety limits.
--
-- Rejects code exceeding `runtime.safety.max_code_bytes` and, when required,
-- code that fails the parse check.
---@param code string Code to validate.
---@param current_cfg table Active configuration carrying `runtime.safety`.
---@return table|nil A `code_too_large` or `parse_unsafe` error table.
---@private
local function safety_error(code, current_cfg)
  local safety = current_cfg.runtime.safety
  if #code > safety.max_code_bytes then
    return eval_error('code_too_large', 'Evaluation exceeded runtime.safety.max_code_bytes', false)
  end
  if safety.require_parse_ok and not parse_ok(code) then
    return eval_error('parse_unsafe', 'Evaluation failed the parse safety check', false)
  end
  return nil
end

--- Append an entry to the bounded evaluation history.
--
-- Trims the oldest entries so the history never exceeds
-- `runtime.history.max_entries`.
---@param entry table Completed evaluation record.
---@return nil
---@note History is intentionally bounded.
---@private
local function record(entry)
  local max_entries = cfg().runtime.history.max_entries
  history[#history + 1] = entry
  while #history > max_entries do
    table.remove(history, 1)
  end
end

--- Cancel and clear the pending auto-eval debounce timer, if any.
---@return nil
---@private
local function stop_auto_timer()
  if auto_timer == nil then
    return
  end
  pcall(vim.fn.timer_stop, auto_timer)
  auto_timer = nil
end

--- Cancel pending auto-evaluation and any in-flight session evaluation.
--
-- Stops the debounce timer and forwards `cancel_eval` to the current runtime
-- session when it implements that method.
---@param reason string|nil Cancellation reason forwarded to the session.
---@param bufnr bufnr|nil Buffer whose evaluation should be cancelled.
---@return nil
---@note Only evaluation work is cancelled; the helper is not killed.
function M.cancel_auto_eval(reason, bufnr)
  stop_auto_timer()
  local session = runtime.instance()
  if session and type(session.cancel_eval) == 'function' then
    session:cancel_eval(reason or 'auto_eval_cancel', bufnr)
  end
end

--- Evaluate Strudel code from an explicit buffer and scope.
--
-- Validates `bufnr`, resolves the scope to a range, composes the code, applies
-- safety limits (with a whole-buffer fallback for unsafe fragments), emits
-- `StrdlEvalPre`/`StrdlEvalPost`, marks the evaluated range and delegates to
-- the runtime session's `evaluate` transport. Results are recorded in bounded
-- history and relayed through the callback as `(err, result)`.
---@param opts table|nil Options: `bufnr`, `scope`, `mini`, `session`,
--   `auto_eval`, `autostart`, `override_safety`, `fragment_context`.
---@param callback callback|nil Called as `(err, result)` when the run settles.
---@return boolean|nil `true` when the request was dispatched, nil on validation
--   or safety failure.
---@return table|nil An error table on validation or safety failure, else nil.
---@note No argument means the whole `buffer`; `bufnr` defaults to the current
--   buffer. Evaluation never mutates buffer contents.
---@note `auto_eval` runs are refresh-only and cannot start a set; an explicit
--   `autostart` is downgraded when audio consent is not granted.
---@note Auto-eval debouncing is latest-wins: a new change cancels the previously
--   scheduled run.
---@see strdl.runtime.instance
function M.eval(opts, callback)
  if type(opts) ~= 'table' then
    opts = {}
  end
  callback = callback or function() end
  if not opts.auto_eval then
    stop_auto_timer()
  end

  local bufnr, bufnr_err = validate_bufnr(opts.bufnr or vim.api.nvim_get_current_buf())
  if bufnr_err then
    callback(bufnr_err, nil)
    return nil, bufnr_err
  end

  local scope, range, scope_err = resolve_scope(opts, bufnr)
  if scope_err then
    callback(scope_err, nil)
    return nil, scope_err
  end

  assert(range ~= nil, 'a resolved scope always carries a range')
  local direct_text = range.text
  range = vim.deepcopy(range)
  range.text = nil

  local current_cfg = cfg()
  local node_session = runtime.instance()
  local code, resolved_scope = compose(opts, bufnr, scope, range, direct_text)
  local session_name = opts.session or current_cfg.runtime.default_session
  local should_hush = current_cfg.runtime.eval.should_hush.fragment == true
  if scope == 'buffer' then
    should_hush = current_cfg.runtime.eval.should_hush.buffer == true
  end

  if opts.override_safety ~= true then
    local err = safety_error(code, current_cfg)
    if err and resolved_scope == 'fragment' then
      local fallback_code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), '\n')
      local fallback_err = safety_error(fallback_code, current_cfg)
      local fallback_reason = err.code
      if not fallback_err then
        code = fallback_code
        resolved_scope = 'buffer'
        should_hush = current_cfg.runtime.eval.should_hush.buffer == true
        range = whole_range(bufnr)
        err = nil
        notify_warn('Unsafe fragment composition; evaluating the whole buffer instead.')
        log(node_session, 'warn', 'Unsafe fragment composition; fell back to buffer', {
          kind = 'safety_refusal',
          code = fallback_reason,
          reason = 'fragment_fallback',
        })
      else
        err = fallback_err or err
      end
    end

    if err then
      notify_warn(err.message)
      log(node_session, 'warn', err.message, {
        kind = 'safety_refusal',
        code = err.code,
        reason = 'eval_rejected',
      })
      emit('StrdlEvalPost', {
        bufnr = bufnr,
        range = range,
        scope = scope,
        ok = false,
        latency_ms = 0,
        error = err,
        session = session_name,
      })
      perf.record_eval(0, err.code)
      callback(err, { ok = false, reason = err.code })
      return nil, err
    end
  end

  perf.record_eval_trigger()
  emit('StrdlEvalPre', {
    bufnr = bufnr,
    range = range,
    scope = scope,
    code = code,
    session = session_name,
    should_hush = should_hush,
  })
  ui.mark_eval(bufnr, range)

  local started = now_ms()
  local settled = false
  --- Settle an evaluation exactly once.
  --
  -- Clears the visual eval mark, emits `StrdlEvalPost`, records performance and
  -- bounded history, then invokes the caller's callback. Only the first call
  -- for a given run has any effect.
  ---@param err table|nil Evaluation error, if any.
  ---@param result table|nil Evaluation result from the session.
  ---@param reason string|nil Reason code used for performance accounting.
  ---@return nil
  ---@private
  local function finish(err, result, reason)
    if settled then
      return
    end
    settled = true
    ui.clear_eval(bufnr)

    local latency = now_ms() - started
    local ok = err == nil and (result == nil or result.ok ~= false)
    local post = {
      bufnr = bufnr,
      range = range,
      scope = scope,
      ok = ok,
      latency_ms = latency,
      session = session_name,
    }
    if err then
      post.error = vim.deepcopy(err)
    end
    emit('StrdlEvalPost', post)
    perf.record_eval(latency, reason or (err and err.code))

    local session = runtime.instance()
    record({
      timestamp = os.time(),
      bufnr = bufnr,
      range = range,
      scope = scope,
      resolved_scope = resolved_scope,
      provider = session and session.provider and session.provider.name or current_cfg.runtime.provider,
      code = code,
      success = ok,
      latency_ms = latency,
      error = err and vim.deepcopy(err) or nil,
      reason = reason,
      session = session_name,
    })

    if err then
      callback(err, result)
    else
      callback(nil, result)
    end
  end

  if not node_session then
    local err = eval_error('runtime_unavailable', 'Start or connect a runtime before evaluating', true)
    finish(err, { ok = false, reason = err.code }, err.code)
    return nil, err
  end

  local autostart = opts.autostart
  if autostart == nil then
    autostart = current_cfg.runtime.eval.autostart == true and opts.auto_eval ~= true
  end
  -- Visual feedback must not depend on an audio grant. Without consent,
  -- evaluate in refresh-only mode so pattern events and draw frames still
  -- animate; audio playback still requires explicit per-session consent.
  local consent_granted = (node_session and node_session.consent == 'granted')
    or vim.g.strdl_autoplay_granted == true
  if autostart and not consent_granted then
    autostart = false
    notify_warn('Audio consent not granted; evaluated without starting a set. Use :StrdlEnableAudio for playback.')
    log(node_session, 'info', 'Evaluated in refresh-only mode without audio consent', {
      kind = 'autostart_downgraded',
      reason = 'autoplay_consent_required',
    })
  end
  if opts.auto_eval then
    autostart = false
    if current_cfg.runtime.eval.auto_eval_mode == 'refresh_only' then
      notify_warn('Auto-eval refresh_only skipped starting a set.')
    end
    log(node_session, 'info', 'Auto-eval cannot start a set', {
      kind = 'auto_eval_skip',
      reason = current_cfg.runtime.eval.auto_eval_mode,
    })
  end

  local meta = {
    bufnr = bufnr,
    scope = scope,
    autostart = autostart,
    should_hush = should_hush,
    source_range = range,
    fragment_context = resolved_scope == 'buffer' and 'none'
      or current_cfg.runtime.eval.fragment_context or 'definitions',
    session = session_name,
  }

  node_session:evaluate(code, meta, function(err, result)
    finish(err, result, err and err.code or (result and result.reason) or nil)
  end)
  return true, nil
end

--- Return recent evaluation history entries.
--
-- Applies a session filter and a limit clamped to the configured maximum. Code
-- text is omitted unless both the request and the debug config allow it;
-- `code_length` is always included.
---@param opts table|nil Options: `limit` number, `session` string,
--   `include_code` boolean.
---@return table[] The most recent matching entries, oldest first.
---@see strdl.eval.eval
function M.history(opts)
  opts = type(opts) == 'table' and opts or {}
  local max_entries = cfg().runtime.history.max_entries
  local limit = opts.limit
  if type(limit) ~= 'number' then
    limit = max_entries
  end
  limit = math.max(0, math.min(math.floor(limit), max_entries))

  local include_code = opts.include_code == true and cfg().debug.include_code == true
  local filtered = {}
  for _, entry in ipairs(history) do
    if opts.session == nil or entry.session == opts.session then
      filtered[#filtered + 1] = vim.deepcopy(entry)
    end
  end

  local out = {}
  local start = math.max(1, #filtered - limit + 1)
  for index = start, #filtered do
    local entry = filtered[index]
    if not include_code then
      entry.code_length = entry.code and #entry.code or 0
      entry.code = nil
    end
    out[#out + 1] = entry
  end
  return out
end

-- A save-triggered eval refreshes the sidebar the same way pressing R does,
-- after the run has been recorded. Defer out of fast helper-event contexts.
local AUTO_ERROR_COOLDOWN_MS = 10000
local auto_error_state = { code = nil, at = 0 }

--- Report an evaluation error from a save or auto-eval autocmd.
---
--- Benign latest-wins cancellation and supersession are ignored. Auto-eval
--- errors are throttled per code to avoid a notice on every edit.
---@param err table|string|nil Evaluation error.
---@param auto boolean True for debounced auto-eval, false for save-eval.
---@return nil Nothing; an actionable error emits a non-modal warning.
---@private
local function report_eval_error(err, auto)
  if not err then
    return
  end
  local code = type(err) == 'table' and err.code or nil
  if code == 'eval_cancelled' or code == 'eval_superseded' then
    return
  end
  if auto then
    local now = (vim.uv and vim.uv.hrtime and vim.uv.hrtime()
      or os.clock() * 1000000000) / 1000000
    if code ~= nil and code == auto_error_state.code
      and now - auto_error_state.at < AUTO_ERROR_COOLDOWN_MS then
      return
    end
    auto_error_state = { code = code, at = now }
  end
  local message = (type(err) == 'table' and (err.message or code)) or tostring(err)
  if message ~= '' then
    notify.warn(message)
  end
end

--- Refresh the sidebar after a save-triggered evaluation.
--
-- Resolves `strdl.sidebar` lazily and defers to the main loop when invoked from
-- a fast event context. Sidebar failures are swallowed deliberately.
---@return nil
---@private
local function refresh_sidebar_after_eval()
  local ok, sidebar = pcall(require, 'strdl.sidebar')
  if not ok or type(sidebar.refresh) ~= 'function' then
    return
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function() pcall(sidebar.refresh) end)
  else
    pcall(sidebar.refresh)
  end
end

--- Register evaluation autocmds once.
--
-- Creates/clears the `strdl_eval_auto` augroup and installs handlers for
-- `TextChanged`/`TextChangedI` (debounced auto-eval), `BufWritePost`
-- (save-eval), `BufLeave`, `FocusLost` and `User StrdlRuntimeError`
-- (cancellation). Guarded by `autocmds_ready` so repeated setup is a no-op.
---@return nil
---@note Auto-eval is latest-wins: each change restarts the debounce timer.
---@private
local function ensure_autocmds()
  if autocmds_ready then
    return
  end
  vim.api.nvim_create_augroup(AUTOGROUP, { clear = true })

  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = AUTOGROUP,
    callback = function(args)
      if not auto_eval_enabled then
        return
      end
      local current_cfg = cfg()
      if vim.bo[args.buf].filetype ~= current_cfg.filetype then
        return
      end
      stop_auto_timer()
      local delay = current_cfg.runtime.eval.debounce_ms
      auto_timer = vim.fn.timer_start(delay, function()
        auto_timer = nil
        if auto_eval_enabled and vim.api.nvim_buf_is_valid(args.buf) then
          M.eval({ scope = 'auto', bufnr = args.buf, auto_eval = true }, function(err)
            report_eval_error(err, true)
          end)
        end
      end)
    end,
    desc = 'strdl.nvim debounced auto-eval',
  })

  vim.api.nvim_create_autocmd('BufWritePost', {
    group = AUTOGROUP,
    callback = function(args)
      if not save_eval_enabled then
        return
      end
      local current_cfg = cfg()
      if vim.bo[args.buf].filetype ~= current_cfg.filetype then
        return
      end
      -- A save-triggered eval is a manual-style eval: it honours consent and
      -- runtime.eval.autostart so playback can actually update on save.
      M.eval({ scope = 'buffer', bufnr = args.buf }, function(err, result)
        report_eval_error(err, false)
        refresh_sidebar_after_eval()
        return result
      end)
    end,
    desc = 'strdl.nvim evaluate the buffer after a Strudel file is saved',
  })

  vim.api.nvim_create_autocmd('BufLeave', {
    group = AUTOGROUP,
    callback = function(args)
      if auto_eval_enabled then
        M.cancel_auto_eval('buffer_leave', args.buf)
      end
    end,
    desc = 'strdl.nvim auto-eval buffer cancellation',
  })

  vim.api.nvim_create_autocmd('FocusLost', {
    group = AUTOGROUP,
    callback = function()
      if auto_eval_enabled then
        M.cancel_auto_eval('focus_lost')
      end
    end,
    desc = 'strdl.nvim auto-eval focus cancellation',
  })

  vim.api.nvim_create_autocmd('User', {
    group = AUTOGROUP,
    pattern = 'StrdlRuntimeError',
    callback = function()
      M.cancel_auto_eval('eval_error')
    end,
    desc = 'strdl.nvim auto-eval error cancellation',
  })

  autocmds_ready = true
end

--- Enable or disable debounced auto-evaluation.
--
-- Enabling registers the evaluation autocmds; disabling stops any pending
-- debounce timer. Auto-eval runs are refresh-only and never start a set.
---@param enabled boolean|nil True to enable; any other value disables.
---@return boolean The resulting auto-eval state.
function M.set_auto_eval(enabled)
  auto_eval_enabled = enabled == true
  if auto_eval_enabled then
    ensure_autocmds()
  else
    stop_auto_timer()
  end
  return auto_eval_enabled
end

--- Toggle debounced auto-evaluation.
---@return boolean The resulting auto-eval state.
---@see strdl.eval.set_auto_eval
function M.toggle_auto_eval()
  return M.set_auto_eval(not auto_eval_enabled)
end

--- Report whether debounced auto-evaluation is enabled.
---@return boolean True while auto-eval is active.
function M.auto_eval_enabled()
  return auto_eval_enabled
end

--- Enable or disable evaluation on buffer save.
--
-- Enabling registers the evaluation autocmds so `BufWritePost` can evaluate the
-- whole buffer in a manual-style run that honours consent and autostart.
---@param enabled boolean|nil True to enable; any other value disables.
---@return boolean The resulting save-eval state.
function M.set_save_eval(enabled)
  save_eval_enabled = enabled == true
  if save_eval_enabled then
    ensure_autocmds()
  end
  return save_eval_enabled
end

--- Toggle evaluation on buffer save.
---@return boolean The resulting save-eval state.
---@see strdl.eval.set_save_eval
function M.toggle_save_eval()
  return M.set_save_eval(not save_eval_enabled)
end

--- Report whether evaluation on buffer save is enabled.
---@return boolean True while save-eval is active.
function M.save_eval_enabled()
  return save_eval_enabled
end

--- Initialise evaluation state and autocmds.
--
-- Clears history and timers, derives flags from `runtime.auto_eval` and
-- `runtime.eval.on_save`, recreates the augroup and registers autocmds when
-- either mode is enabled. Call once during plugin setup.
---@param current_cfg table|nil Resolved plugin configuration.
---@return nil
---@see strdl.eval.ensure_autocmds
function M.setup(current_cfg)
  history = {}
  auto_eval_enabled = current_cfg and current_cfg.runtime and current_cfg.runtime.auto_eval == true
  save_eval_enabled = current_cfg and current_cfg.runtime and current_cfg.runtime.eval
    and current_cfg.runtime.eval.on_save == true or false
  auto_timer = nil
  autocmds_ready = false
  vim.api.nvim_create_augroup(AUTOGROUP, { clear = true })
  if auto_eval_enabled or save_eval_enabled then
    ensure_autocmds()
  end
end

--- Reset evaluation state for tests.
--
-- Clears history, stops the debounce timer and disables both auto-eval and
-- save-eval without touching Neovim autocmds.
---@return nil
---@private
function M._reset()
  history = {}
  stop_auto_timer()
  auto_eval_enabled = false
  save_eval_enabled = false
end

return M
