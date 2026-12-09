local M = {}

local roll = require('strdl.visualization.visualizers.roll')
local viewport = require('strdl.visualization.core.viewport')

-- Punchcard is registered as a painter and runs against the Drawer's final
-- haps. It therefore reflects transformations applied after the painter was
-- attached, and reuses the same hap/source-range data as mini-notation
-- highlighting instead of issuing a second query.
function M.render(opts)
  opts = type(opts) == 'table' and opts or {}
  local draw_time = type(opts.draw_time) == 'table' and opts.draw_time or { -2, 2 }
  local draw_options = viewport.from_draw_time(draw_time, { fold = 1 })
  local roll_opts = {}
  for key, value in pairs(opts) do
    roll_opts[key] = value
  end
  roll_opts.cycles = draw_options.cycles
  roll_opts.playhead = draw_options.playhead
  roll_opts.fold = draw_options.fold

  local result = roll.render(roll_opts)
  result.meta.direct = false
  result.meta.transformation_aware = true
  result.meta.reuses_source_data = true
  result.meta.draw_time = { draw_time[1], draw_time[2] }
  return result
end

return M
