local M = {}

M.BOOLEAN_FLAGS = { 'no_color', 'reduce_motion', 'ascii_only', 'event_summary' }
M.SUMMARY_CODE = 'visual_event_summary'

local ASCII_GLYPHS = {
  ['♪'] = 'n',
  ['♫'] = 'n',
  ['●'] = 'o',
  ['•'] = 'o',
  ['✦'] = '*',
  ['→'] = '>',
}

function M.normalize(options)
  options = type(options) == 'table' and options or {}
  local result = {
    palette = options.palette == 'colorblind' and 'colorblind' or 'default',
  }
  for _, flag in ipairs(M.BOOLEAN_FLAGS) do
    result[flag] = options[flag] == true
  end
  return result
end

function M.highlight(accessible, default_highlight, colorblind_highlight)
  accessible = M.normalize(accessible)
  if accessible.no_color then
    return ''
  elseif accessible.palette == 'colorblind' then
    return colorblind_highlight or default_highlight
  end
  return default_highlight
end

function M.tags(accessible)
  accessible = M.normalize(accessible)
  local tags = {}
  if accessible.palette == 'colorblind' then
    tags[#tags + 1] = 'palette=colorblind'
  end
  if accessible.no_color then
    tags[#tags + 1] = 'color=none'
  end
  if accessible.reduce_motion then
    tags[#tags + 1] = 'motion=discrete'
  end
  if accessible.ascii_only then
    tags[#tags + 1] = 'glyphs=ascii'
  end
  if accessible.event_summary then
    tags[#tags + 1] = 'summary=on'
  end
  return table.concat(tags, ' ')
end

function M.glyph(accessible, label, fallback)
  accessible = M.normalize(accessible)
  local char = tostring(fallback or (label and label:sub(1, 1) or 'e'))
  if not accessible.ascii_only then
    return char
  end
  if ASCII_GLYPHS[char] then
    return ASCII_GLYPHS[char]
  end
  if char:byte() ~= nil and char:byte() < 128 then
    return char
  end
  return '?'
end

function M.log_summary(session, summary, accessible)
  accessible = M.normalize(accessible)
  if not accessible.event_summary or type(session) ~= 'table' or type(session.log) ~= 'function' then
    return false
  end

  local text = 'strdl visual event summary '
    .. tostring(summary.source) .. ' ' .. tostring(summary.view)
    .. ' cycle=' .. tostring(summary.cycle)
    .. ' events=' .. tostring(#summary.events)
    .. '\n' .. table.concat(summary.text or {}, '\n')
  local data = {
    code = M.SUMMARY_CODE,
    source = summary.source,
    view = summary.view,
    window = summary.window,
    cycle = summary.cycle,
    events = #summary.events,
  }
  local ok = pcall(session.log, session, 'info', text, data)
  return ok
end

return M
