--- Opt-in advanced editor features sharing the R-45 engine lifecycle.
--
-- Aggregates the navigation, documentation, semantic-highlight and panel
-- subsystems behind one setup/status/shutdown facade. Every feature is gated
-- by `config.editor.advanced.*`; buffer contents are never mutated for editing
-- setup, folds or highlighting. These editor clients stay separate from the
-- `strudel-lsp-server` contract.
---@module 'strdl.editor.advanced'

local M = {}

local decorations = require('strdl.editor.decorations')
local navigation = require('strdl.editor.navigation')
local documentation = require('strdl.editor.documentation')
local semantic = require('strdl.editor.semantic')
local panels = require('strdl.editor.panels')

M.navigation = navigation
M.documentation = documentation
M.semantic = semantic
M.panels = panels

-- R-50 candidates are opt-in and share the R-45 engine lifecycle.
--- Configure the advanced editor features from an options table.
--
-- Enables each subsystem only when its matching flag is exactly `true`:
-- `navigation`, `documentation`, `semantic_highlights` and `panels`. No buffer
-- lines are changed.
---@param opts table|nil Options carrying the per-feature enable flags.
---@return boolean Always `true` after setup.
---@see strdl.editor.navigation.setup
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  navigation.setup({ enable = opts.navigation == true })
  documentation.setup({ enable = opts.documentation == true })
  semantic.setup({ enable = opts.semantic_highlights == true }, decorations)
  panels.setup({ enable = opts.panels == true })
  return true
end

--- Report the enabled state of each advanced feature.
---@return table<string,boolean> Map of `navigation`, `documentation`,
--   `semantic_highlights` and `panels` to their enabled flags.
function M.status()
  return {
    navigation = navigation.is_enabled(),
    documentation = documentation.is_enabled(),
    semantic_highlights = semantic.is_enabled(),
    panels = panels.is_enabled(),
  }
end

--- Tear down all advanced features in reverse setup order.
---@note Side effect: closes the panel, clears semantic decorations and
--   highlights, and disables documentation and navigation.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  panels.shutdown()
  semantic.shutdown()
  documentation.shutdown()
  navigation.shutdown()
end

return M
