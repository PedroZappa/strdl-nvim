local M = {}

M.VERSION = 1
M.PHASE = 'foundation'

M.events = require('strdl.visualization.core.events')
M.timeline = require('strdl.visualization.core.timeline')
M.viewport = require('strdl.visualization.core.viewport')
M.coordinates = require('strdl.visualization.core.coordinates')
M.colors = require('strdl.visualization.core.colors')
M.scheduler = require('strdl.visualization.core.scheduler')
M.backends = require('strdl.visualization.backends.interface')
M.visualizers = require('strdl.visualization.visualizers')

function M.status()
  return {
    version = M.VERSION,
    phase = M.PHASE,
    operations = vim.tbl_count(M.backends.OPERATIONS),
    max_events = M.events.MAX_EVENTS,
  }
end

return M
