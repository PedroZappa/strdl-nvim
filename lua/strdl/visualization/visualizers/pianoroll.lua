local M = {}

local roll = require('strdl.visualization.visualizers.roll')

-- Piano roll visualizes the pattern at the call site. Options such as cycles,
-- playhead, overscan and fold are supplied by the caller; transformations added
-- later in the chain are deliberately not part of this event set.
function M.render(opts)
  local result = roll.render(opts)
  result.meta.direct = true
  result.meta.transformation_aware = false
  result.meta.reuses_source_data = false
  return result
end

return M
