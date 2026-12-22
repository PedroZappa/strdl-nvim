--- Network sample maps registered by the hidden Strudel runtime.
--
-- Shared by the sidebar Sounds section and the samples picker so both show the
-- same maps. These URLs are display and insertion data only: neither consumer
-- fetches them. Evaluation of an inserted `samples(url)` call may fetch audio
-- and remains an explicit user action.
---@module 'strdl.sample_maps'

local M = {}

--- Maps pre-registered by the hidden page under ADR-0031.
--
-- Each row is `{ name = string, url = string }`. The hidden page registers the
-- same URLs at startup; this table only feeds editor UI and snippets.
---@type table[]
M.NETWORK = {
  { name = 'tidal-drum-machines', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/tidal-drum-machines.json' },
  { name = 'Dirt-Samples', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/Dirt-Samples.json' },
  { name = 'piano', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/piano.json' },
  { name = 'vcsl', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/vcsl.json' },
  { name = 'mridangam', url = 'https://raw.githubusercontent.com/felixroos/dough-samples/main/mridangam.json' },
  { name = 'uzu-drumkit', url = 'https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json' },
  { name = 'tidal-drum-machines-alias', url = 'https://raw.githubusercontent.com/todepond/samples/main/tidal-drum-machines-alias.json' },
}

--- Return the pre-registered network maps for the effective configuration.
--
-- Returns an empty list when `runtime.network.sample_maps = false` so the
-- sidebar Sounds section and samples picker do not advertise maps the hidden
-- engine did not register.
---@return table[] Network map entries with `name` and `url`.
function M.network_entries()
  local config = require('strdl.config')
  local current = config.get() or config.defaults()
  if current.runtime.network.sample_maps == false then
    return {}
  end
  return M.NETWORK
end

return M
