local M = {}

local ui = require('strdl.ui')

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
}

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

function M.open(opts)
  opts = type(opts) == 'table' and opts or {}
  local bufnr = ui.open_buffer('strdl://tutorial', M.lines(), 'strdl-tutorial')
  return bufnr
end

M.show = M.open

return M