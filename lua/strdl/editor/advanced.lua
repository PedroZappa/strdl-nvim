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
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  navigation.setup({ enable = opts.navigation == true })
  documentation.setup({ enable = opts.documentation == true })
  semantic.setup({ enable = opts.semantic_highlights == true }, decorations)
  panels.setup({ enable = opts.panels == true })
  return true
end

function M.status()
  return {
    navigation = navigation.is_enabled(),
    documentation = documentation.is_enabled(),
    semantic_highlights = semantic.is_enabled(),
    panels = panels.is_enabled(),
  }
end

function M.shutdown()
  panels.shutdown()
  semantic.shutdown()
  documentation.shutdown()
  navigation.shutdown()
end

return M
