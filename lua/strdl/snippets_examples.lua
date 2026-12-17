--- Snippet picker rows built from the bundled offline Strudel reference.
--
-- Converts the `examples` arrays in `lua/strdl/data/reference.json` into
-- deterministic picker entries with method names, descriptions, category tags
-- and prepared source lines. These rows are virtual: their content comes from
-- the offline dataset rather than a file, so they need no external-path trust
-- and write nothing. Picking an entry still never evaluates it.
---@module 'strdl.snippets_examples'

local M = {}

local reference = require('strdl.reference')

--- Split a reference example into source lines.
--
-- Normalizes CRLF and ensures a trailing newline so the iterator yields the
-- final line. Empty text yields an empty list.
---@param text string Example source text.
---@return string[] Source lines for the snippet entry.
---@private
local function example_lines(text)
  local normalized = text:gsub('\r\n', '\n')
  if normalized == '' then
    return {}
  end
  if normalized:sub(-1) ~= '\n' then
    normalized = normalized .. '\n'
  end
  local lines = {}
  for line in normalized:gmatch('([^\n]*)\n') do
    lines[#lines + 1] = line
  end
  return lines
end

--- Build a stable path-safe key from a reference method name.
--
-- Keeps alphanumerics, underscores, dots and hyphens; replaces other
-- characters with underscores. Empty or non-string input yields `'example'`.
---@param name any Candidate method name.
---@return string Sanitized key used in ids and virtual paths.
---@private
local function safe_key(name)
  if type(name) ~= 'string' or name == '' then
    return 'example'
  end
  local key = (name:gsub('[^%w_.-]', '_'))
  return key == '' and 'example' or key
end

--- Build display and search tags for a reference example.
--
-- Always includes `reference`, then the entry category and up to six method
-- tags, dropping duplicates case-insensitively.
---@param ref table Source reference entry.
---@return string[] Tags for filtering and display.
---@private
local function entry_tags(ref)
  local tags, seen = {}, {}
  --- Append one tag when non-empty and not already present.
  ---@param value any Candidate tag.
  ---@private
  ---@return nil Nothing; the function acts through side effects.
  local function add(value)
    if type(value) ~= 'string' or value == '' then
      return
    end
    local key = value:lower()
    if not seen[key] then
      seen[key] = true
      tags[#tags + 1] = value
    end
  end
  add('reference')
  add(ref.category)
  for _, tag in ipairs(type(ref.tags) == 'table' and ref.tags or {}) do
    add(tag)
    if #tags >= 8 then
      break
    end
  end
  return tags
end

--- Test a virtual entry against a literal filter.
--
-- Matches case-insensitively against name, id, virtual path, description and
-- tags and the example source lines. An empty filter matches every entry.
---@param entry table Virtual snippet entry.
---@param filter string|nil Filter text.
---@return boolean True when any field matches.
---@private
local function matches_filter(entry, filter)
  if not filter or filter == '' then
    return true
  end
  local needle = filter:lower()
  for _, field in ipairs({
    entry.name, entry.id, entry.path, entry.description, table.concat(entry.lines, '\n'),
  }) do
    if type(field) == 'string' and field:lower():find(needle, 1, true) then
      return true
    end
  end
  for _, tag in ipairs(entry.tags) do
    if tag:lower():find(needle, 1, true) then
      return true
    end
  end
  return false
end

--- Build picker rows for all offline reference examples.
--
-- Iterates reference entries in dataset order, drops repeated example text,
-- assigns stable `snippet:reference/<method>-<index>` ids and sorts rows by id.
-- Unavailable reference data yields an empty list without raising.
---@param opts table|nil Options: `filter` string.
---@return table[] Virtual snippet entries, possibly empty.
function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  local all, seen = {}, {}
  for _, ref in ipairs(reference.entries()) do
    if type(ref) == 'table' then
      local name = type(ref.name) == 'string' and ref.name or ''
      local key = safe_key(name)
      local examples = type(ref.examples) == 'table' and ref.examples or {}
      for index, example in ipairs(examples) do
        if type(example) == 'string' and example ~= '' then
          local dedupe = (example:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', ''))
          if dedupe ~= '' and not seen[dedupe] then
            seen[dedupe] = true
            all[#all + 1] = {
              path = 'strdl://reference/' .. key .. '-' .. index,
              id = 'snippet:reference/' .. key .. '-' .. index,
              name = name ~= '' and (name .. ' ' .. index) or ('example ' .. index),
              description = type(ref.description) == 'string' and ref.description or '',
              tags = entry_tags(ref),
              lines = example_lines(example),
              virtual = true,
              source = type(ref.source) == 'string' and ref.source or 'strudel.cc reference',
            }
          end
        end
      end
    end
  end

  local out = {}
  for _, entry in ipairs(all) do
    if matches_filter(entry, opts.filter) then
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(left, right)
    return left.id < right.id
  end)
  return out
end

return M
