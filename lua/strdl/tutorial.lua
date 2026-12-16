--- In-editor quick-start tutorial for strdl.nvim.
--
-- Owns the lesson content and renders it into a scratch buffer through
-- `strdl.ui`. The text states the hidden-runtime and explicit audio-consent
-- contract; displaying it never evaluates Strudel code.
---@module 'strdl.tutorial'

local M = {}

local ui = require('strdl.ui')

--- Ordered quick-start lessons.
--
-- Each entry has a `title` and a list of `lines` displayed in the tutorial
-- buffer. The text covers the hidden runtime, audio consent, evaluation,
-- stop/panic, visuals and the one-command `:StrdlGo` first set.
---@class strdl.tutorial.Lesson
---@field title string Lesson heading.
---@field lines string[] Display lines for the lesson.
M.lessons = {
  {
    title = 'Start the hidden runtime',
    lines = {
      '1. :StrdlStart starts a hidden runtime without audio.',
      '   No browser window is opened by default.',
    },
  },
  {
    title = 'Grant audio consent',
    lines = {
      '2. :StrdlEnableAudio explicitly grants audio for this session.',
      '   Consent is never simulated automatically.',
    },
  },
  {
    title = 'Evaluate code',
    lines = {
      '3. :StrdlEval or <leader>sE evaluates the whole buffer.',
      '   <leader>se evaluates the smallest meaningful fragment.',
    },
  },
  {
    title = 'Stop and panic',
    lines = {
      '4. :StrdlStop stops playback.',
      '   :StrdlPanic or <leader>sH mutes, stops, and hushes.',
    },
  },
  {
    title = 'Visuals',
    lines = {
      '5. :StrdlVisual on enables inline image frames (bare toggles).',
      '   Eval is audio-only while visuals are off; :StrdlVisual off clears them.',
    },
  },
  {
    title = 'One-command first set',
    lines = {
      '6. <leader>sg / :StrdlGo runs the whole first set:',
      '   visuals on, runtime started, session audio granted,',
      '   then the buffer evaluated.',
      '   <leader>sG is used when sg is already taken.',
    },
  },
}

--- Build the tutorial buffer lines from `M.lessons`.
--
-- Prepends a title header, appends a help-reference footer and inserts a
-- blank line after each lesson.
---@return string[] Lines ready for display.
function M.lines()
  local out = { 'strdl.nvim quick start', '' }
  for _, lesson in ipairs(M.lessons) do
    for _, line in ipairs(lesson.lines) do
      out[#out + 1] = line
    end
    out[#out + 1] = ''
  end
  out[#out + 1] = 'See :help strdl.txt for the full command and API reference.'
  return out
end

--- Open the tutorial in a dedicated scratch buffer.
--
-- Creates or reuses the `strdl://tutorial` buffer with filetype
-- `strdl-tutorial` through `strdl.ui.open_buffer` and displays it in the
-- current window. `opts` is accepted for API compatibility but is unused.
---@param opts table|nil Reserved options (currently unused).
---@return bufnr|nil Tutorial buffer number, or nil when the UI call was deferred.
---@see strdl.ui.open_buffer
function M.open(opts)
  opts = type(opts) == 'table' and opts or {}
  local bufnr = ui.open_buffer('strdl://tutorial', M.lines(), 'strdl-tutorial')
  return bufnr
end

-- Alias for `M.open` retained for callers using `show`.
M.show = M.open

return M