--- Offline Strudel method reference generated from vendored Strudel documentation.
--
-- Loads a JSON catalogue from the runtime path, indexes names and synonyms for
-- lookup, and renders short hover context or full detail panels. The LSP stays
-- authoritative; this provider only appends documentation when opted in. Data
-- loads are lazy, bounded and failures are reported once via a WARN notice.
---@module 'strdl.reference'

local M = {}

local DEFAULT_PATH = 'lua/strdl/data/reference.json'
local SUPPORTED_VERSIONS = { [1] = true, [2] = true }
local MAX_LINES = 14
local MAX_LINE_WIDTH = 72
local MAX_PARAMS = 6
local MAX_EXAMPLES = 4
local MAX_TAGS = 6
local MAX_RETURNS = 2
local MAX_DETAIL_LINES = 60

local state = {
  path = nil,
  data = nil,
  index = {},
  error = nil,
  notified = false,
}

--- Locate the bundled reference data file on the runtime path.
--
-- Uses `nvim_get_runtime_file` for the canonical data path so plugin managers
-- and custom runtime paths resolve identically. No file is opened here.
---@return string|nil First matching path, or nil when not on the runtime path.
---@private
local function default_path()
  local found = vim.api.nvim_get_runtime_file(DEFAULT_PATH, false)
  return found[1]
end

--- Emit a single non-modal warning about unavailable reference data.
--
-- Sets the module's notified flag so repeated load failures do not spam the
-- user. The message is prefixed with the plugin name.
---@param message string Reason the data could not be loaded.
---@note Side effect: one `vim.notify` WARN and a module state mutation.
---@private
---@return nil Nothing; the function acts through side effects.
local function notify_once(message)
  if state.notified then
    return
  end
  state.notified = true
  vim.notify('strdl.nvim: reference data unavailable: ' .. tostring(message),
    vim.log.levels.WARN, { title = 'strdl.nvim' })
end

--- Register a lowercase reference key in the lookup index.
--
-- Empty or non-string keys are ignored. The first entry registered for a key
-- wins, so canonical names and synonyms cannot overwrite earlier entries.
---@param key string Name or synonym to index.
---@param entry table Reference entry stored under the key.
---@private
---@return nil Nothing; the function acts through side effects.
local function add_index(key, entry)
  if type(key) ~= 'string' or key == '' then
    return
  end
  local lowered = key:lower()
  local current = state.index[lowered]
  -- An exact spelling wins over an earlier case-insensitive collision (for
  -- example the mini helper `h` versus the Hydra bridge `H`).
  if not current or (key == entry.name and current.name ~= key) then
    state.index[lowered] = entry
  end
end

--- Configure the reference module and clear any loaded data.
--
-- Accepts an optional explicit data path; passing nil reverts to the bundled
-- file on the runtime path. All cached data, index, error and notice state is
-- reset so a later `load()` re-reads from the new source.
---@param opts table|nil Options: `path` string overrides the data file.
---@return boolean Always true.
---@see strdl.reference.load
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.path = type(opts.path) == 'string' and opts.path or nil
  state.data = nil
  state.index = {}
  state.error = nil
  state.notified = false
  return true
end

--- Lazily load and validate the reference dataset.
--
-- Reads the configured or bundled JSON file once, accepts versions 1 and 2
-- with an `entries` array, and builds a lowercase index of names and synonyms.
-- Missing, unopenable or invalid data sets a sticky error and emits one WARN.
---@return boolean True when data is available, false after a failure.
---@note Side effect: populates module state and may notify once.
function M.load()
  if state.data then
    return true
  end
  if state.error then
    return false
  end
  local path = state.path or default_path()
  if type(path) ~= 'string' or path == '' then
    state.error = 'data file not found'
    notify_once(state.error)
    return false
  end
  local ok, file = pcall(io.open, path, 'r')
  if not ok or not file then
    state.error = 'cannot open data file'
    notify_once(state.error)
    return false
  end
  local content = file:read('*a')
  file:close()
  local decoded_ok, decoded = pcall(vim.json.decode, content)
  if not decoded_ok or type(decoded) ~= 'table'
    or not SUPPORTED_VERSIONS[decoded.version]
    or type(decoded.entries) ~= 'table' then
    state.error = 'invalid data file'
    notify_once(state.error)
    return false
  end
  state.data = decoded
  for _, entry in ipairs(decoded.entries) do
    if type(entry) == 'table' and type(entry.name) == 'string' then
      add_index(entry.name, entry)
      for _, synonym in ipairs(entry.synonyms or {}) do
        add_index(synonym, entry)
      end
    end
  end
  return true
end

--- Look up a single reference entry by name or synonym.
--
-- Matching is case-insensitive after trimming to a non-empty string. Loading
-- is implicit; an unavailable dataset yields nil without further notices.
---@param word string Word to look up.
---@return table|nil Matching reference entry, or nil when absent.
---@see strdl.reference.load
function M.lookup(word)
  if type(word) ~= 'string' or word == '' or not M.load() then
    return nil
  end
  return state.index[word:lower()]
end

--- Return all loaded reference entries.
--
-- Produces a shallow list copy of the dataset entries in their source order.
-- Triggers a lazy load; returns an empty list when data is unavailable.
---@return table[] Reference entries, possibly empty.
function M.entries()
  if not M.load() then
    return {}
  end
  local out = {}
  for index, entry in ipairs(state.data.entries) do
    out[index] = entry
  end
  return out
end

--- Count reference entries per category.
--
-- Entries without a string category are grouped under `'Pattern'`. The result
-- is sorted by category name and derived entirely from the offline dataset.
---@return table[] Rows shaped `{ name = string, count = number }`.
function M.categories()
  local counts = {}
  for _, entry in ipairs(M.entries()) do
    local name = type(entry.category) == 'string' and entry.category or 'Pattern'
    counts[name] = (counts[name] or 0) + 1
  end
  local out = {}
  for name, count in pairs(counts) do
    out[#out + 1] = { name = name, count = count }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- A query matches when its characters appear in order in the name, in any
-- synonym or in any tag. Case is ignored; synonyms and tags are first-class
-- search keys.
--- Match a query as an ordered subsequence of a reference string.
--
-- Case is ignored; every query character must appear in order in the text.
-- An empty query matches everything. Used against names, synonyms and tags.
---@param text any Value to search, converted with `tostring`.
---@param query string Lowercased query characters.
---@return boolean True when the query is a subsequence of `text`.
---@private
local function fuzzy_match(text, query)
  if query == '' then
    return true
  end
  text = tostring(text or ''):lower()
  local at = 1
  for index = 1, #query do
    local found = text:find(query:sub(index, index), at, true)
    if not found then
      return false
    end
    at = found + 1
  end
  return true
end

--- Test whether a reference entry matches a filter query.
--
-- Applies the same subsequence match to the entry name, each synonym and each
-- tag. A non-table entry never matches; an empty query matches all entries.
---@param entry table Reference entry to test.
---@param query string|nil Case-insensitive filter, empty means no filter.
---@return boolean True when any searchable field matches.
function M.matches(entry, query)
  if type(entry) ~= 'table' then
    return false
  end
  local needle = type(query) == 'string' and query:lower() or ''
  if needle == '' then
    return true
  end
  if fuzzy_match(entry.name, needle) then
    return true
  end
  if type(entry.synonyms) == 'table' then
    for _, synonym in ipairs(entry.synonyms) do
      if fuzzy_match(synonym, needle) then
        return true
      end
    end
  end
  if type(entry.tags) == 'table' then
    for _, tag in ipairs(entry.tags) do
      if fuzzy_match(tag, needle) then
        return true
      end
    end
  end
  return false
end

--- Extract the identifier under a buffer position.
--
-- Reads one line without modifying the buffer. Word characters are letters,
-- digits and underscore; the column is clamped to the line bounds. Invalid
-- buffers or non-numeric rows yield nil.
---@param bufnr bufnr Buffer to read.
---@param row number Zero-based line index.
---@param col number Zero-based byte column, as returned by `nvim_win_get_cursor`.
---@return string|nil The identifier at the position, or nil when empty.
function M.word_at(bufnr, row, col)
  if not vim.api.nvim_buf_is_valid(bufnr) or type(row) ~= 'number' then
    return nil
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)
  local line = lines[1]
  if type(line) ~= 'string' then
    return nil
  end
  -- Neovim reports a zero-based column; `line:sub` is one-based.
  local position = math.max(1, math.min(#line, math.floor(tonumber(col) or 0) + 1))
  --- Test whether a one-based byte offset holds an identifier character.
  --
  ---@param index number One-based byte offset in the line.
  ---@return boolean True for ASCII word characters, `$` and UTF-8 bytes.
  ---@private
  local function is_word(index)
    if index < 1 or index > #line then
      return false
    end
    if line:byte(index) >= 128 then
      return true
    end
    return line:sub(index, index):match('[%w_$]') ~= nil
  end
  -- A cursor on a chain separator or paren belongs to the closest identifier,
  -- not to the punctuation itself. Prefer the identifier to the left, then the
  -- one to the right, so `note("c4").gain(0.5)` resolves to `gain` across its
  -- dot and parens instead of returning `)` or `.gain`.
  local anchor = position
  if not is_word(anchor) then
    if is_word(anchor - 1) then
      anchor = anchor - 1
    else
      for index = anchor + 1, math.min(#line, anchor + 8) do
        if is_word(index) then
          anchor = index
          break
        end
      end
      if not is_word(anchor) then
        return nil
      end
    end
  end
  local start, finish = anchor, anchor
  while is_word(start - 1) do
    start = start - 1
  end
  while is_word(finish + 1) do
    finish = finish + 1
  end
  local word = line:sub(start, finish)
  return word ~= '' and word or nil
end

-- Wrap each source line on its own. The generated dataset keeps paragraph and
-- list breaks as newlines, so reflowing the whole description as one paragraph
-- would turn structured docs back into a run-on line.
--- Wrap prose into display lines while preserving source line breaks.
--
-- Each input line is wrapped independently so paragraph and list breaks in the
-- generated dataset remain visible; blank input lines become blank output
-- lines. Width is measured in bytes for these ASCII-oriented documents.
---@param text any Text to wrap; nil becomes an empty string.
---@param width number Maximum characters per output line.
---@return string[] Wrapped lines, empty when the text is empty.
---@private
local function wrap(text, width)
  local lines = {}
  local value = tostring(text or '')
  if value == '' then
    return lines
  end
  for _, paragraph in ipairs(vim.split(value, '\n', { plain = true })) do
    local words = {}
    for word in paragraph:gmatch('%S+') do
      words[#words + 1] = word
    end
    if #words == 0 then
      lines[#lines + 1] = ''
    else
      local current = ''
      for _, word in ipairs(words) do
        if current == '' then
          current = word
        elseif #current + 1 + #word <= width then
          current = current .. ' ' .. word
        else
          lines[#lines + 1] = current
          current = word
        end
      end
      if current ~= '' then
        lines[#lines + 1] = current
      end
    end
  end
  return lines
end

--- Split a reference description into its source lines without reflowing.
--
-- The generated dataset already carries paragraph and list breaks as newlines.
-- Re-wrapping here would add a second, arbitrary break at 72 columns that the
-- float then wraps again at its own width, orphaning words between lines.
---@param text any Description text; nil becomes an empty string.
---@return string[] Source lines with blank lines preserved.
---@private
local function description_lines(text)
  local value = tostring(text or '')
  if value == '' then
    return {}
  end
  return vim.split(value, '\n', { plain = true })
end

--- Append a line to a bounded hover-context list.
--
-- Silently drops lines once the list reaches `MAX_LINES` so hover output stays
-- short. Mutates the supplied list in place.
---@param lines string[] Accumulator of hover lines.
---@param value string Line to append when room remains.
---@private
---@return nil Nothing; the function acts through side effects.
local function push(lines, value)
  if #lines < MAX_LINES then
    lines[#lines + 1] = value
  end
end

-- Appended to editor hover by the opt-in reference provider. LSP remains
-- authoritative; this never replaces or overrides its result.
--- Build a short reference hover for the word under a buffer position.
--
-- Appended to editor hover by the opt-in reference provider; LSP results stay
-- authoritative and are never replaced. Output is capped at `MAX_LINES` and
-- includes a title, wrapped description, bounded parameters, tags, aliases
-- and the first example.
---@param bufnr bufnr Buffer containing the word.
---@param row number Zero-based line index.
---@param col number Byte column within the line.
---@return string[]|nil Formatted hover lines, or nil for an unknown word.
---@see strdl.reference.word_at
function M.context(bufnr, row, col)
  local word = M.word_at(bufnr, row, col)
  local entry = M.lookup(word)
  if not entry then
    return nil
  end
  local lines = {}
  push(lines, 'strdl reference: ' .. tostring(entry.longname or entry.name)
    .. ' (' .. tostring(entry.source or 'core') .. ')')
  for _, line in ipairs(wrap(entry.description, MAX_LINE_WIDTH)) do
    push(lines, line)
  end
  for index, param in ipairs(entry.params or {}) do
    if index > MAX_PARAMS then
      break
    end
    local param_type = type(param.type) == 'string' and param.type or ''
    push(lines, '  ' .. tostring(param.name)
      .. (param_type ~= '' and (' : ' .. param_type) or '')
      .. (param.description and (': ' .. param.description) or ''))
  end
  if entry.tags and #entry.tags > 0 then
    push(lines, '  tags: ' .. table.concat(entry.tags, ', '):sub(1, MAX_LINE_WIDTH))
  end
  if entry.synonyms and #entry.synonyms > 0 then
    push(lines, '  alias: ' .. table.concat(entry.synonyms, ', '))
  end
  if entry.examples and #entry.examples > 0 then
    local example = tostring(entry.examples[1]):gsub('\n', ' ')
    push(lines, '  example: ' .. example:sub(1, MAX_LINE_WIDTH))
  end
  return #lines > 0 and lines or nil
end

--- Build a full reference detail panel for a word.
--
-- Renders the legacy v1 layout for version-1 datasets and a web-REPL-style
-- panel for v2. Output is bounded by `MAX_DETAIL_LINES` and caps parameters,
-- returns and examples. No editor state is changed.
---@param word string Name or synonym to describe.
---@return string[]|nil Detail lines, or nil for an unknown word.
---@see strdl.reference.lookup
function M.detail(word)
  local entry = M.lookup(word)
  if not entry then
    return nil
  end
  local lines = {}
  --- Append a line to the bounded detail accumulator.
  --
  -- Stops adding once `MAX_DETAIL_LINES` is reached. Mutates the local `lines`
  -- table; no other state is touched.
  ---@param value string Line to append when room remains.
  ---@private
  local function add(value)
    if #lines < MAX_DETAIL_LINES then
      lines[#lines + 1] = value
    end
  end
  --- Append a blank separator after non-empty detail content.
  --
  -- Avoids leading and duplicate blank lines between detail sections.
  ---@note Takes no parameters; mutates the local detail line list.
  ---@private
  local function separate()
    if #lines > 0 and lines[#lines] ~= '' then
      add('')
    end
  end
  if state.data and state.data.version == 1 then
    -- Legacy generated dataset: keep the original layout for v1 artifacts.
    add('strdl reference: ' .. tostring(entry.longname or entry.name))
    add('source: ' .. tostring(entry.source or 'core'))
    for _, line in ipairs(description_lines(entry.description)) do
      add(line)
    end
    if entry.params and #entry.params > 0 then
      add('params:')
      for _, param in ipairs(entry.params) do
        add('  ' .. tostring(param.name) .. (param.description and (': ' .. param.description) or ''))
      end
    end
    if entry.synonyms and #entry.synonyms > 0 then
      add('aliases: ' .. table.concat(entry.synonyms, ', '))
    end
    if entry.examples and #entry.examples > 0 then
      add('examples:')
      for _, example in ipairs(entry.examples) do
        add('  ' .. tostring(example):gsub('\n', ' '))
      end
    end
    return lines
  end
  -- v2 dataset: mirror the web REPL documentation panel.
  add(tostring(entry.name))
  if entry.tags and #entry.tags > 0 then
    add(table.concat(entry.tags, ', '))
  end
  if entry.synonyms and #entry.synonyms > 0 then
    add('Synonyms: ' .. table.concat(entry.synonyms, ', '))
  end
  for _, line in ipairs(description_lines(entry.description)) do
    add(line)
  end
  if entry.params and #entry.params > 0 then
    separate()
    add('Arguments')
    add('')
    for index, param in ipairs(entry.params) do
      if index > MAX_PARAMS then
        break
      end
      local param_type = type(param.type) == 'string' and param.type or ''
      local description = type(param.description) == 'string' and param.description or ''
      add('  ' .. tostring(param.name)
        .. (param_type ~= '' and (' : ' .. param_type) or '')
        .. (description ~= '' and (' - ' .. description) or ''))
    end
  end
  if entry.returns and #entry.returns > 0 then
    local values = {}
    for index, value in ipairs(entry.returns) do
      if index > MAX_RETURNS then
        break
      end
      values[#values + 1] = tostring(value)
    end
    if #values > 0 then
      add('Returns ' .. table.concat(values, ' or '))
    end
  end
  if entry.examples and #entry.examples > 0 then
    separate()
    add('Examples')
    for index, example in ipairs(entry.examples) do
      if index > MAX_EXAMPLES then
        break
      end
      add(tostring(example):gsub('\n', ' '))
    end
  end
  return lines
end

--- Report the lazy-load state of the offline reference dataset.
--
-- Describes whether data is loaded, its entry count, the number of indexed
-- keys and the last load error, without triggering a load or mutating state.
---@return table<string,any> Fields `loaded`, `entries`, `indexed` and `error`.
function M.status()
  return {
    loaded = state.data ~= nil,
    entries = state.data and #state.data.entries or 0,
    indexed = vim.tbl_count(state.index),
    error = state.error,
  }
end

--- Reset all reference module state.
--
-- Re-runs `setup` with empty options, clearing cached data, index, custom path
-- and the one-shot notice flag. Used on plugin teardown and reload.
---@see strdl.reference.setup
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  M.setup({})
end

return M
