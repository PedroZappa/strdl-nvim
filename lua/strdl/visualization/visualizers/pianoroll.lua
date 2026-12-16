--- Native `_pianoroll` visualizer.
--
-- Thin wrapper over `roll.render` for the hidden engine's `_pianoroll`
-- payload: haps carrying timing, note/value, label and source-range fields.
-- Renders the pattern at the call site, so caller-supplied options such as
-- `cycles`, `playhead`, `overscan` and `fold` define the window. Transformations
-- added later in the chain are deliberately outside this event set, and the
-- source `steps` are reused only to place the inline frame.
---@module 'strdl.visualization.visualizers.pianoroll'

local M = {}

local roll = require('strdl.visualization.visualizers.roll')

-- Piano roll visualizes the pattern at the call site. Options such as cycles,
-- playhead, overscan and fold are supplied by the caller; transformations added
-- later in the chain are deliberately not part of this event set.
--- Render a native piano-roll frame for the `_pianoroll` payload.
--
-- Delegates geometry to `roll.render` with the caller's options, then marks
-- the result as a direct, non-transformation-aware view that does not reuse
-- source data. Rollover options (`cycles`, `playhead`, `overscan`, `fold`) and
-- label/color/tag settings are forwarded unchanged.
---@param opts table|nil Roll options with the event list in `events`.
---@return table Roll frame with `operations` and a `meta` summary.
---@see strdl.visualization.visualizers.roll.render
function M.render(opts)
  local result = roll.render(opts)
  result.meta.direct = true
  result.meta.transformation_aware = false
  result.meta.reuses_source_data = false
  return result
end

return M
