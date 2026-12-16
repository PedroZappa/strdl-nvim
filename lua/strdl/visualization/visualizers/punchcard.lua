--- Native `_punchcard` visualizer.
--
-- Registers as a painter over the Drawer's final haps, so it reflects
-- transformations applied after the painter was attached and reuses the same
-- hap/source-range data as mini-notation highlighting. Derives its time window
-- from `draw_time` through the viewport helper and delegates bar geometry to
-- `roll.render`, matching Strudel's native punchcard steps.
---@module 'strdl.visualization.visualizers.punchcard'

local M = {}

local roll = require('strdl.visualization.visualizers.roll')
local viewport = require('strdl.visualization.core.viewport')

-- Punchcard is registered as a painter and runs against the Drawer's final
-- haps. It therefore reflects transformations applied after the painter was
-- attached, and reuses the same hap/source-range data as mini-notation
-- highlighting instead of issuing a second query.
--- Render a native punchcard frame for the `_punchcard` payload.
--
-- Converts `draw_time` (default `{-2, 2}`) into `cycles`, `playhead` and
-- `fold`, forwards all other roll options unchanged and marks the result as
-- transformation-aware and source-data-reusing. Explicit `cycles`/`playhead`
-- values are intentionally overridden by the derived window.
---@param opts table|nil Roll options plus `draw_time` and the event list in `events`.
---@return table Roll frame with `operations` and a `meta` summary including
--   the derived `draw_time`.
---@see strdl.visualization.visualizers.roll.render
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
