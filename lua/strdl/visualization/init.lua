--- Aggregator for the visualization subsystem.
--
-- Re-exports the core primitives, backend interfaces, visualizer adapters and
-- the native inline-image editor bridge under one namespace. `status` exposes
-- a versioned, read-only capability snapshot for health checks and tests.
---@module 'strdl.visualization'

local M = {}

M.VERSION = 1
M.PHASE = 'foundation'

M.events = require('strdl.visualization.core.events')
M.timeline = require('strdl.visualization.core.timeline')
M.viewport = require('strdl.visualization.core.viewport')
M.coordinates = require('strdl.visualization.core.coordinates')
M.colors = require('strdl.visualization.core.colors')
M.scheduler = require('strdl.visualization.core.scheduler')
M.history = require('strdl.visualization.core.history')
M.painters = require('strdl.visualization.core.painters')
M.collector = require('strdl.visualization.core.collector')
M.backends = require('strdl.visualization.backends.interface')
M.capabilities = require('strdl.visualization.backends.capabilities')
M.visualizers = require('strdl.visualization.visualizers')
M.editor = require('strdl.visualization.editor')

--- Report a read-only snapshot of the visualization subsystem.
--
-- Surfaces the schema version, development phase, registered backend
-- operation count and normalized event ceiling from the re-exported modules.
---@return table<string,any> Snapshot with `version`, `phase`, `operations` and
--   `max_events` fields.
function M.status()
  return {
    version = M.VERSION,
    phase = M.PHASE,
    operations = vim.tbl_count(M.backends.OPERATIONS),
    max_events = M.events.MAX_EVENTS,
  }
end

return M
