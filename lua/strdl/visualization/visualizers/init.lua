--- Registry of native pattern visualizers.
--
-- Re-exports the roll-based views (`roll`, `pianoroll`, `punchcard`,
-- `spiral`), the analyser views (`scope`, `spectrum`), the pitch wheel and the
-- animation adapter. Each visualizer consumes a hidden-engine graphics-call
-- payload and returns backend-independent operations plus a `meta` summary.
---@module 'strdl.visualization.visualizers'

local M = {}

M.roll = require('strdl.visualization.visualizers.roll')
M.pianoroll = require('strdl.visualization.visualizers.pianoroll')
M.punchcard = require('strdl.visualization.visualizers.punchcard')
M.spiral = require('strdl.visualization.visualizers.spiral')
M.pitchwheel = require('strdl.visualization.visualizers.pitchwheel')
M.animate = require('strdl.visualization.visualizers.animate')
M.scope = require('strdl.visualization.visualizers.scope')
M.spectrum = require('strdl.visualization.visualizers.spectrum')

return M
