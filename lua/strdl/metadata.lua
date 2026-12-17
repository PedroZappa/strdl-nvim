--- Editor-side `@strdl` metadata header insertion and updating.
--
-- Owns the buffer edit behind `:StrdlMetadata` and `<leader>sM`. The header
-- dialect is exactly the one `strdl.snippets` parses (`// @strdl key: value`),
-- so a saved file becomes a valid snippet without a second format. The module
-- never evaluates, starts a session, requests consent or touches global state
-- beyond the target buffer and non-modal notices.
---@module 'strdl.metadata'

local M = {}

local notify = require('strdl.notify')

--- Header keys in the order they are written and prompted.
---@type string[]
local KEYS = { 'title', 'tags', 'description' }

--- Maximum length of one sanitized metadata value.
---@type integer
local MAX_VALUE = 200

--- Build an `{ code, message }` error for a refused metadata edit.
---@param code string Stable error code.
---@param message string Human-readable reason.
---@return table Error carrying `code` and `message`.
---@private
local function fail(code, message)
  return { code = code, message = message }
end

--- Report a refusal or outcome non-modally without ever raising.
---@param message string Text to show.
---@param level string|nil Optional log level name: `'warn'` or `'info'`.
---@return nil Nothing; the function notifies.
---@private
local function report(message, level)
  local level_id = level == 'warn' and vim.log.levels.WARN or vim.log.levels.INFO
  notify.safe('strdl.nvim metadata: ' .. message, level_id, { title = 'strdl.nvim' })
end

--- Recognize a `@strdl` header line and extract its key and value.
--
-- Accepts both comment styles the snippet parser reads. A line that starts a
-- `@strdl` header but has an unknown key or empty value still counts as a
-- header line for placement, but yields no parsed key/value.
---@param line string Source line to inspect.
---@return boolean True when the line is a `@strdl` header line.
---@return string|nil Parsed key from the allowlisted keys, or nil.
---@return string|nil Parsed value, or nil.
---@private
local function header_line(line)
  local rest = line:match('^%s*//%s*@strdl%s+(.-)$')
  if not rest then
    rest = line:match('^%s*%-%-%s*@strdl%s+(.-)$')
  end
  if not rest then
    return false, nil, nil
  end
  local key, value = rest:match('^([%w_]+)%s*:%s*(.-)%s*$')
  if key and value ~= '' and (key == 'title' or key == 'tags' or key == 'description') then
    return true, key, value
  end
  return true, nil, nil
end

--- Sanitize one prompt or option value into a single bounded header value.
--
-- Trims surrounding whitespace, rejects control characters (which would break
-- the one-line header format) and bounds the length. An empty string is valid
-- for optional keys and means "omit this key".
---@param value string|nil Raw value to sanitize.
---@return string|nil Sanitized value, or nil when validation failed.
---@return table|nil Error when the value is not a string, is multi-line or is too long.
---@private
local function sanitize(value)
  if type(value) ~= 'string' then
    return nil, fail('invalid_value', 'metadata values must be strings')
  end
  local trimmed = vim.trim(value)
  if trimmed:find('%c') then
    return nil, fail('invalid_value', 'metadata values must be single-line')
  end
  if #trimmed > MAX_VALUE then
    return nil, fail('value_too_long', 'metadata values are limited to ' .. MAX_VALUE .. ' characters')
  end
  return trimmed, nil
end

--- Treat a missing optional key as an empty value.
--
-- Only `title` is required; omitted `tags` and `description` keys mean "do not
-- write this header line" rather than invalid input.
---@param key string Header key being sanitized.
---@param value any Raw value from the caller.
---@return any Empty string for a missing optional key, otherwise the raw value.
---@private
local function value_or_empty(key, value)
  if value == nil and key ~= 'title' then
    return ''
  end
  return value
end

--- Read existing metadata values and header line positions from buffer lines.
--
-- Later duplicate keys overwrite earlier ones, so an updated header always
-- reflects the last written value. Every `@strdl` line index is returned so
-- callers can detect a split header instead of silently mangling it.
---@param lines string[] Buffer lines to scan.
---@return table<string,string> Values keyed by title, tags and description.
---@return integer[] Line indexes (1-based) of every `@strdl` header line.
---@private
local function parse_header(lines)
  local values = {}
  local indexes = {}
  for index, line in ipairs(lines) do
    local is_header, key, value = header_line(line)
    if is_header then
      indexes[#indexes + 1] = index
      if key then
        values[key] = value
      end
    end
  end
  return values, indexes
end

--- Render sanitized values as canonical `// @strdl` header lines.
--
-- Empty optional values are omitted because the snippet parser rejects an
-- empty `key:` value. Callers validate that a title is present.
---@param values table<string,string> Sanitized values.
---@return string[] Header lines in canonical key order.
---@private
local function build_header(values)
  local lines = {}
  for _, key in ipairs(KEYS) do
    local value = values[key]
    if type(value) == 'string' and value ~= '' then
      lines[#lines + 1] = '// @strdl ' .. key .. ': ' .. value
    end
  end
  return lines
end

--- Derive the default title from a buffer's file name.
--
-- Strips a single extension and falls back to `Untitled` for unnamed or empty
-- buffers so a first prompt always offers a usable title.
---@param bufnr bufnr Target buffer.
---@return string Default title for the prompt.
---@private
local function default_title(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == '' then
    return 'Untitled'
  end
  local base = (vim.fs.basename(name) or ''):gsub('%.[^%.]+$', '')
  return base ~= '' and base or 'Untitled'
end

--- Locate the 0-based line range a new header must replace.
--
-- With no existing header the empty range at row 0 is returned (insert at the
-- top). A header split into non-contiguous blocks is rejected so no lines are
-- silently dropped. The caller uses one `nvim_buf_set_lines` call with this
-- range, which is one undo step and needs no Tree-sitter restart.
---@param lines string[] Original buffer lines.
---@return integer 0-based start row of the replaced range.
---@return integer 0-based exclusive end row of the replaced range.
---@return integer Number of existing header lines replaced.
---@return table|nil `non_contiguous_header` error, or nil.
---@private
local function header_range(lines)
  local _, indexes = parse_header(lines)
  local count = #indexes
  if count == 0 then
    return 0, 0, 0, nil
  end
  local first, last = indexes[1], indexes[count]
  if last - first + 1 ~= count then
    return 0, 0, 0, fail('non_contiguous_header',
      'multiple separate @strdl header blocks; merge them before retrying')
  end
  return first - 1, last, count, nil
end

--- Apply sanitized values to one buffer in a single undoable edit.
--
-- Requires a valid Strudel buffer with a non-empty title. Sanitizes and bounds
-- every value here so direct callers cannot inject a multi-line header, writes
-- the canonical header at the top or replaces an existing contiguous header in
-- place, adjusts the cursor by the net line delta when the buffer is visible,
-- and emits a non-modal notice. Nothing is evaluated.
---@param bufnr bufnr Target buffer.
---@param values table<string,string> Values; `title` must be non-empty after trimming.
---@return table|nil Result with `bufnr`, `changed`, `updated` and `header_lines`.
---@return table|nil `invalid_bufnr`, `not_strudel`, `invalid_title` or `non_contiguous_header` error.
function M.apply(bufnr, values)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, fail('invalid_bufnr', 'metadata requires a valid buffer')
  end
  if vim.bo[bufnr].filetype ~= 'strudel' then
    return nil, fail('not_strudel', 'metadata is only available in Strudel buffers')
  end
  if type(values) ~= 'table' then
    return nil, fail('invalid_title', 'a non-empty title is required')
  end
  local clean = {}
  for _, key in ipairs(KEYS) do
    local value, sanitize_err = sanitize(value_or_empty(key, values[key]))
    if sanitize_err then
      return nil, sanitize_err
    end
    clean[key] = value
  end
  if clean.title == '' then
    return nil, fail('invalid_title', 'a non-empty title is required')
  end

  local header = build_header(clean)
  local start, last, count, err = header_range(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  if err then
    report(err.message, 'warn')
    return nil, err
  end

  local delta = #header - count
  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  vim.api.nvim_buf_set_lines(bufnr, start, last, false, header)
  if win and cursor then
    local row = cursor[1] - 1
    if row >= start then
      row = math.max(0, row + delta)
    end
    pcall(vim.api.nvim_win_set_cursor, win, { row + 1, cursor[2] or 0 })
  end

  report(count > 0 and 'metadata header updated' or 'metadata header inserted')
  return { bufnr = bufnr, changed = true, updated = count > 0, header_lines = #header }, nil
end

--- Prompt for metadata values and apply them to a buffer.
--
-- Prompts title, tags and description in order with defaults from the current
-- header. Cancelling any prompt leaves the buffer untouched. With `opts.values`
-- prompts are skipped, which is the programmatic and test path. Completion is
-- reported through `callback(err, result)`; the boolean return only says
-- whether prompting or a direct apply was started.
---@param opts table|nil Options: `bufnr` and optional `values`.
---@param callback callback|nil Completion callback called as `(err, result)`.
---@return boolean True when prompting or a direct apply was started.
---@see strdl.metadata.apply
function M.prompt(opts, callback)
  local options = type(opts) == 'table' and opts or {}
  local done = type(callback) == 'function' and callback or function() end
  local bufnr = options.bufnr or vim.api.nvim_get_current_buf()
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    local err = fail('invalid_bufnr', 'metadata requires a valid buffer')
    report(err.message, 'warn')
    done(err)
    return false
  end
  if vim.bo[bufnr].filetype ~= 'strudel' then
    local err = fail('not_strudel', 'metadata is only available in Strudel buffers')
    report(err.message, 'warn')
    done(err)
    return false
  end

  local existing = parse_header(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  local defaults = {
    title = existing.title or default_title(bufnr),
    tags = existing.tags or '',
    description = existing.description or '',
  }

  if type(options.values) == 'table' then
    local values = {}
    for _, key in ipairs(KEYS) do
      local value, err = sanitize(value_or_empty(key, options.values[key]))
      if err then
        report(err.message, 'warn')
        done(err)
        return false
      end
      values[key] = value
    end
    local result, apply_err = M.apply(bufnr, values)
    done(apply_err, result)
    return apply_err == nil
  end

  local values = {}
  --- Prompt the next key and either recurse or apply the collected values.
  --
  -- A cancelled prompt reports `cancelled` with no buffer change; an invalid
  -- value reports an error through the completion callback.
  ---@param index integer 1-based index into `KEYS`.
  ---@return nil Nothing; the function acts through the remaining prompts.
  ---@private
  local function prompt_key(index)
    local key = KEYS[index]
    vim.ui.input({ prompt = 'Strudel ' .. key .. ': ', default = defaults[key] }, function(value)
      if value == nil then
        done(nil, { bufnr = bufnr, changed = false, cancelled = true })
        return
      end
      local clean, err = sanitize(value)
      if err then
        report(err.message, 'warn')
        done(err)
        return
      end
      values[key] = clean
      if index < #KEYS then
        prompt_key(index + 1)
        return
      end
      local result, apply_err = M.apply(bufnr, values)
      done(apply_err, result)
    end)
  end

  prompt_key(1)
  return true
end

return M
