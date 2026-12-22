--- Audio sample discovery and picker source for Strudel.
--
-- Scans a configured sample root for common audio extensions, building local
-- entries only for files that pass workspace trust and readability checks, and
-- optionally adds virtual entries for the runtime's network sample maps,
-- sample-focused snippets and sample-tagged offline reference examples.
-- Virtual entries need no trust grant and are never fetched by a pick action.
-- Trust failures are recorded and emitted as WARN notices. Sample pick actions
-- insert code into a buffer; they never evaluate automatically.
---@module 'strdl.samples'

local M = {}

local config = require('strdl.config')
local sample_maps = require('strdl.sample_maps')
local snippets = require('strdl.snippets')
local snippets_examples = require('strdl.snippets_examples')
local workspace = require('strdl.workspace')

M.ACTIONS = snippets.ACTIONS

local EXTENSIONS = { '.wav', '.wave', '.flac', '.mp3', '.ogg', '.aiff', '.aif' }
local SAMPLE_TAGS = {
  samples = true, sample = true, ['sample-map'] = true, sampler = true,
  network = true, bank = true, superdough = true, wavetable = true,
}
local last_errors = {}
local ALL_SOURCE = nil

--- Resolve the effective configuration table.
--
-- Falls back to canonical defaults before setup has run.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Normalize a path, resolving it against an optional base directory.
--
-- Absolute paths are kept as-is; relative paths are joined onto `base`.
-- A leading slash or Windows drive letter marks an absolute path, so a drive
-- path is never appended to the workspace root. The result is made absolute
-- and normalized when `vim.fs.abspath` exists, otherwise `fnamemodify(':p')`
-- is used.
---@param path string|nil Path to normalize.
---@param base string|nil Base directory for relative paths.
---@return string|nil Absolute normalized path, or nil for empty input.
---@private
local function normalize(path, base)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local absolute = path:match('^[/\\]') or path:match('^%a:[/\\]')
  local target = base and not absolute and vim.fs.joinpath(base, path) or path
  if vim.fs.abspath then
    return vim.fs.normalize(vim.fs.abspath(target))
  end
  return vim.fs.normalize(vim.fn.fnamemodify(target, ':p'))
end

--- Record a sample error and emit a WARN notice.
--
-- Appends `{ path, message }` to the module's bounded-by-caller error list and
-- notifies once per skipped file. Mutates module state.
---@param path string Sample or directory implicated in the failure.
---@param message string Reason the sample was skipped.
---@private
---@return nil Nothing; the function acts through side effects.
local function record_error(path, message)
  last_errors[#last_errors + 1] = { path = path, message = message }
  vim.notify('strdl.nvim sample skipped (' .. path .. '): ' .. message, vim.log.levels.WARN, {
    title = 'strdl.nvim',
  })
end

--- Extract the lowercase file extension of a path.
--
-- Looks only at the basename and returns the extension including its dot.
---@param path string File path to inspect.
---@return string Lowercase extension, or `''` when absent.
---@private
local function extension(path)
  return vim.fs.basename(path):lower():match('%.[^%.]+$') or ''
end

--- Test whether a path has a supported audio extension.
--
-- Supported formats are WAV, WAVE, FLAC, MP3, OGG, AIFF and AIF, compared
-- case-insensitively.
---@param path string File path to test.
---@return boolean True for a recognized audio file extension.
---@private
local function is_sample(path)
  local ext = extension(path)
  for _, candidate in ipairs(EXTENSIONS) do
    if ext == candidate then
      return true
    end
  end
  return false
end

--- Express a sample path relative to a root when possible.
--
-- Falls back to the basename when the path is not directly under `root`.
---@param root string|nil Workspace root for display purposes.
---@param path string Absolute sample path.
---@return string Relative display path or basename.
---@private
local function relative_path(root, path)
  if root and path:sub(1, #root + 1) == root .. '/' then
    return path:sub(#root + 2)
  end
  return vim.fs.basename(path)
end

--- Build a picker entry for a trusted sample file.
--
-- Produces a row with a stable id, absolute path, display name, description,
-- a single preview line and a `sample` source marker. The `trusted` flag is
-- set because callers only invoke this after trust checks pass.
---@param root string|nil Workspace root used for the display path.
---@param path string Absolute sample path.
---@return table Picker entry describing the sample.
---@private
local function entry_for(root, path)
  local relative = relative_path(root, path)
  return {
    id = 'sample:' .. relative,
    path = path,
    name = vim.fs.basename(path),
    description = 'local sample: ' .. relative,
    tags = { 'sample' },
    lines = { relative },
    source = 'sample',
    trusted = true,
  }
end

--- Test whether a snippet entry is about samples.
--
-- Matches the metadata tags used by the shipped snippets and the offline
-- reference, including sample maps, banks, samplers and wavetable sounds.
---@param entry table Snippet-like entry carrying a `tags` list.
---@return boolean True when at least one sample tag is present.
---@private
local function is_sample_snippet(entry)
  if type(entry.tags) ~= 'table' then
    return false
  end
  for _, tag in ipairs(entry.tags) do
    if type(tag) == 'string' and SAMPLE_TAGS[tag:lower()] then
      return true
    end
  end
  return false
end

--- Build virtual entries for the runtime's network sample maps.
--
-- Each row inserts the map's `samples('<url>')` call. The URLs are the same
-- table the sidebar shows; nothing is fetched while browsing.
---@return table[] Virtual sample-map entries.
---@private
local function network_entries()
  local out = {}
  for _, map in ipairs(sample_maps.network_entries()) do
    if type(map.name) == 'string' and type(map.url) == 'string' then
      out[#out + 1] = {
        id = 'sample:network/' .. map.name,
        path = 'strdl://sample-map/' .. map.name,
        name = map.name,
        description = 'network sample map: fetching needs network on evaluation',
        tags = { 'network', 'sample-map', 'sample' },
        lines = { "samples('" .. map.url .. "')" },
        source = 'sample-map',
        virtual = true,
      }
    end
  end
  return out
end

--- Build virtual entries from curated sample snippets.
--
-- Reuses the shipped snippet rows whose tags mark them as sample-related, but
-- gives them virtual paths so a pick cannot overwrite the shipped file.
---@return table[] Virtual entries built from shipped snippets.
---@private
local function curated_entries()
  local out = {}
  for _, entry in ipairs(snippets.available({})) do
    if vim.startswith(entry.id, 'snippet:builtin/') and is_sample_snippet(entry) then
      local name = vim.fs.basename(entry.path)
      out[#out + 1] = {
        id = 'sample:snippet/' .. name,
        path = 'strdl://sample-snippet/' .. name,
        name = entry.name,
        description = type(entry.description) == 'string' and entry.description or '',
        tags = vim.deepcopy(entry.tags),
        lines = vim.deepcopy(entry.lines),
        source = 'snippet',
        origin = entry.path,
        virtual = true,
      }
    end
  end
  return out
end

--- Build virtual entries from sample-tagged offline reference examples.
--
-- Keeps the method description and tags so filtering works like the snippet
-- picker, while namespacing the id and path for the sample picker.
---@return table[] Virtual entries built from reference examples.
---@private
local function reference_entries()
  local out = {}
  for _, entry in ipairs(snippets_examples.available({})) do
    if is_sample_snippet(entry) then
      local key = entry.id:gsub('^snippet:reference/', '')
      out[#out + 1] = {
        id = 'sample:reference/' .. key,
        path = 'strdl://sample-reference/' .. key,
        name = entry.name,
        description = entry.description,
        tags = vim.deepcopy(entry.tags),
        lines = vim.deepcopy(entry.lines),
        source = 'reference',
        virtual = true,
      }
    end
  end
  return out
end

--- Resolve and validate the configured sample root.
--
-- Uses `opts.root` or `workspace.sample_root`, resolved against the workspace
-- root, then requires `workspace.ensure_readable`. Invalid or untrusted roots
-- produce an error table rather than a path.
---@param opts table Picker options possibly carrying `root`.
---@return string|nil Absolute trusted root, or nil on failure.
---@return table|nil Error with `code` and `message` on failure.
---@private
local function resolve_root(opts)
  local root = workspace.root()
  local requested = opts.root or cfg().workspace.sample_root
  if type(requested) ~= 'string' or requested == '' then
    return nil, { code = 'invalid_sample_root', message = 'sample root must be a non-empty string' }
  end
  local resolved = normalize(requested, root)
  if not resolved then
    return nil, { code = 'invalid_sample_root', message = 'sample root could not be resolved' }
  end
  local trusted, trust_err = workspace.ensure_readable(resolved, 'sample_root')
  if not trusted then
    return nil, trust_err
  end
  return resolved, nil
end

--- Return a copy of the errors recorded by the last scan.
--
-- Each error is `{ path = string, message = string }`. The copy prevents
-- callers from mutating module state.
---@return table[] Recorded sample errors, possibly empty.
function M.errors()
  return vim.deepcopy(last_errors)
end

--- Discover available local samples under the configured root.
--
-- Resets recorded errors, walks the sample root recursively, deduplicates and
-- sorts results, and skips files that are not audio, are outside trusted
-- roots, or are unreadable. Skips are recorded and notified. An optional
-- literal filter narrows results by name, path or description.
---@param opts table|nil Options: `root` string override, `filter` string.
---@return table[] Sample picker entries, possibly empty.
---@see strdl.samples.errors
function M.available(opts)
  opts = type(opts) == 'table' and opts or {}
  last_errors = {}
  local root, root_err = resolve_root(opts)
  if not root then
    local reason = root_err or {}
    record_error(tostring(opts.root or cfg().workspace.sample_root), reason.message)
    return {}
  end
  if vim.fn.isdirectory(root) ~= 1 then
    record_error(root, 'directory is missing')
    return {}
  end

  local paths = vim.fn.glob(vim.fs.joinpath(root, '**', '*'), true, true)
  table.sort(paths)
  local entries = {}
  local seen = {}
  for _, path in ipairs(paths) do
    local normalized = normalize(path)
    if normalized and not seen[normalized] and is_sample(normalized) then
      seen[normalized] = true
      if not workspace.is_trusted(normalized) then
        record_error(normalized, 'file is outside trusted roots')
      elseif vim.fn.filereadable(normalized) ~= 1 then
        record_error(normalized, 'file is not readable')
      else
        entries[#entries + 1] = entry_for(workspace.root(), normalized)
      end
    end
  end
  table.sort(entries, function(left, right)
    return left.path < right.path
  end)

  if not opts.filter or opts.filter == '' then
    return entries
  end
  local needle = opts.filter:lower()
  local filtered = {}
  for _, entry in ipairs(entries) do
    if entry.name:lower():find(needle, 1, true)
      or entry.path:lower():find(needle, 1, true)
      or entry.description:lower():find(needle, 1, true) then
      filtered[#filtered + 1] = entry
    end
  end
  return filtered
end

--- Discover samples from all available sources.
--
-- Combines trusted local files with virtual network maps, curated sample
-- snippets and sample-tagged offline reference examples. Repeated source text
-- is dropped and an optional literal filter searches names, ids, descriptions,
-- tags and source lines. Local files keep their workspace-trust checks;
-- virtual entries are plugin data and are never fetched here.
---@param opts table|nil Options: `root` string override, `filter` string.
---@return table[] Sample picker entries, possibly empty.
---@see strdl.samples.available
function M.available_all(opts)
  opts = type(opts) == 'table' and opts or {}
  local entries, seen = {}, {}

  --- Append unseen entries, keyed by their source text.
  ---@param candidates table[] Candidate entries in source order.
  ---@private
  ---@return nil Nothing; the function acts through side effects.
  local function add(candidates)
    for _, entry in ipairs(candidates) do
      local key = table.concat(entry.lines or {}, '\n')
      if key ~= '' and not seen[key] then
        seen[key] = true
        entries[#entries + 1] = entry
      end
    end
  end

  add(M.available(opts))
  add(network_entries())
  add(curated_entries())
  add(reference_entries())

  if not opts.filter or opts.filter == '' then
    return entries
  end
  local needle = opts.filter:lower()
  local filtered = {}
  for _, entry in ipairs(entries) do
    local text = table.concat({
      entry.name, entry.id, entry.description,
      table.concat(entry.tags or {}, ' '), table.concat(entry.lines or {}, '\n'),
    }, ' ')
    if text:lower():find(needle, 1, true) then
      filtered[#filtered + 1] = entry
    end
  end
  return filtered
end

--- Normalize a sample pick action name.
--
-- Delegates to `strdl.snippets.normalize_action`, so samples share the same
-- action vocabulary as snippets.
---@param action string|nil Action name, or nil for the default.
---@return string|nil Canonical action name, or nil when invalid.
---@return table|nil `invalid_action` error on invalid input.
function M.normalize_action(action)
  return snippets.normalize_action(action)
end

--- Format a sample picker row as its display name.
--
---@param entry table|nil Sample picker row.
---@return string Entry name, or an empty string for nil input.
function M.format_item(entry)
  return entry and entry.name or ''
end

--- Format a sample pick action for display.
--
-- Delegates to `strdl.snippets.format_action` for consistent key and label
-- rendering across snippet and sample pickers.
---@param action string|table|nil Action name or action row.
---@return string Formatted picker label, or `''` when unknown.
function M.format_action(action)
  return snippets.format_action(action)
end

--- Produce preview lines for a sample picker row.
--
-- Uses prepared lines directly for virtual entries. Revalidates workspace
-- trust and readability for real sample paths, using the entry's prepared
-- lines when present and otherwise falling back to its relative display path.
-- Trust and readability failures return an error table.
---@param entry table|nil Sample picker row carrying a `path`.
---@return string[]|nil Preview lines, or nil on failure.
---@return table|nil Error with `code` and `message` on failure.
function M.preview_lines(entry)
  if type(entry) ~= 'table' or type(entry.path) ~= 'string' then
    return nil, { code = 'invalid_entry', message = 'sample entry is missing a path' }
  end
  if entry.virtual then
    if type(entry.lines) == 'table' and next(entry.lines) then
      return vim.deepcopy(entry.lines)
    end
    return nil, { code = 'unreadable_sample', message = 'virtual sample entry has no source lines' }
  end
  local trusted, trust_err = workspace.ensure_readable(entry.path, 'sample_load')
  if not trusted then
    return nil, trust_err
  end
  if vim.fn.filereadable(entry.path) ~= 1 then
    return nil, { code = 'unreadable_sample', message = 'sample file is not readable' }
  end
  if type(entry.lines) == 'table' and next(entry.lines) then
    return vim.deepcopy(entry.lines)
  end
  return { relative_path(workspace.root(), entry.path) }
end

--- Apply a sample pick action to the selected entry.
--
-- Validates via `preview_lines`, then delegates to snippet line application so
-- the same new-buffer, insert-at-cursor and preview-only actions are used.
-- Only text is placed; the snippet is never evaluated automatically.
---@param entry table|nil Selected sample picker row.
---@param opts table|nil Action options such as `action` and `bufnr`.
---@return any The application result or false on failure.
---@return table|nil Error when the result is false.
---@note Snippet pick actions never evaluate automatically.
function M.load(entry, opts)
  local lines, err = M.preview_lines(entry)
  if not lines then
    return false, err
  end
  return snippets.apply_lines(entry, lines, opts)
end

--- Normalize the sample picker specification and options.
--
-- Accepts the literal `'local:'` source string or an options table, merges
-- caller options, and defaults the prompt and empty message. Sets the picker's
-- `source` to this module so its own availability and load functions are used.
-- `'all:'` selects the combined source instead of local files only.
---@param spec string|table|nil Picker source spec: `'local:'`, `'all:'` or options.
---@param opts table|nil Additional picker options.
---@return table|nil Normalized picker options or nil on invalid spec.
---@return table|nil Error on unsupported or invalid input.
---@private
local function normalize_spec(spec, opts)
  opts = type(opts) == 'table' and vim.deepcopy(opts) or {}
  if type(spec) == 'string' then
    if spec == 'all:' then
      opts.prompt = opts.prompt or 'Strdl samples'
      opts.empty_message = opts.empty_message or 'strdl.nvim: no samples found'
      opts.source = ALL_SOURCE
      return opts, nil
    end
    if spec ~= 'local:' then
      return nil, { code = 'unsupported_sample_source', message = 'Use "local:" or "all:" samples' }
    end
    opts.prompt = opts.prompt or 'Strdl local samples'
    opts.empty_message = opts.empty_message or 'strdl.nvim: no local samples found'
    opts.source = M
    return opts, nil
  elseif type(spec) == 'table' then
    local merged = vim.tbl_extend('force', spec, opts)
    merged.prompt = merged.prompt or 'Strdl local samples'
    merged.empty_message = merged.empty_message or 'strdl.nvim: no local samples found'
    merged.source = M
    return merged, nil
  end
  return nil, { code = 'invalid_sample_spec', message = 'Use "local:", "all:" or an options table' }
end

--- Open the sample picker.
--
-- Normalizes the spec, reports invalid input with a WARN notice, then uses
-- Telescope when available and the snippet fallback picker otherwise.
---@param spec string|table|nil Picker source spec: `'local:'`, `'all:'` or options.
---@param opts table|nil Additional picker options such as `filter` or `action`.
---@return any The chosen picker's result or false on invalid spec.
---@return table|nil Error when the result is false.
function M.pick(spec, opts)
  local pick_opts, err = normalize_spec(spec, opts)
  if not pick_opts then
    vim.notify(err and err.message or 'invalid sample source', vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false, err
  end
  local telescope = require('strdl.telescope')
  if telescope.available() then
    return telescope.pick(pick_opts)
  end
  return snippets.fallback_pick(pick_opts)
end

--- Source adapter exposing the combined availability function to shared pickers.
---
--- Copies the module's functions so the Telescope and fallback pickers keep
--- their common contract while the `'all:'` spec uses `available_all`.
---@return table Combined picker source exposing `available_all`.
---@private
local function build_all_source()
  local source = vim.tbl_extend('force', {}, M)
  source.available = M.available_all
  return source
end

ALL_SOURCE = build_all_source()

--- Clear sample module state for tests and reloads.
--
-- Empties recorded errors only; no buffers, windows or configuration are
-- modified.
---@note Takes no parameters and returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
function M._reset()
  last_errors = {}
end

return M
