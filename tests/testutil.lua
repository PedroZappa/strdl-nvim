local M = {}

local use_color = os.getenv('NO_COLOR') == nil and os.getenv('STRDL_NO_COLOR') == nil
local esc = string.char(27)

local function ansi(code)
  return use_color and (esc .. '[' .. code .. 'm') or ''
end

local C = {
  reset = ansi(0),
  bold = ansi(1),
  red = ansi(31),
  green = ansi(32),
  yellow = ansi(33),
  blue = ansi(34),
  cyan = ansi(36),
  gray = ansi(90),
}

local passed = 0
local failed = 0
local failures = {}
local finished = false

local function emit(line)
  io.write(tostring(line) .. '\n')
  io.flush()
end

local function tag(text, color)
  return color .. text .. C.reset
end

local function indent(text, prefix)
  return tostring(text):gsub('\r?\n', '\n' .. prefix)
end

function M.eq(actual, expected, message)
  if actual ~= expected then
    error((message or 'values differ') .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual), 2)
  end
end

function M.ok(condition, message)
  if not condition then
    error(message or 'assertion failed', 2)
  end
end

function M.contains(list, value)
  for _, item in ipairs(list or {}) do
    if item == value then
      return true
    end
  end
  return false
end

function M.run(name, fn)
  local ok, err = pcall(fn)

  if ok then
    passed = passed + 1
    emit('  ' .. tag('PASS', C.green) .. '  ' .. name)
    return true
  end

  failed = failed + 1
  local message = tostring(err)
  local trace = debug.traceback('', 2)
  failures[#failures + 1] = { name = name, message = message, trace = trace }

  emit('  ' .. tag('FAIL', C.red) .. '  ' .. name)
  emit('      ' .. C.red .. indent(message, '      ') .. C.reset)

  local machine_message = message:gsub('[\r\n]+', ' ')
  emit('STRDL_TEST_FAIL ' .. name .. ' :: ' .. machine_message)
  return false
end

function M.stats()
  return { passed = passed, failed = failed, total = passed + failed }
end

function M.finish()
  if finished then
    return
  end
  finished = true

  local total = passed + failed
  emit('')
  if failed == 0 then
    emit(tag('Summary', C.bold) .. ': ' .. tag(passed .. ' passed', C.green) .. ', 0 failed, ' .. total .. ' total checks')
  else
    emit(tag('Summary', C.bold) .. ': ' .. tag(passed .. ' passed', C.green) .. ', '
      .. tag(failed .. ' failed', C.red) .. ', ' .. total .. ' total checks')
    emit('')
    emit(tag('Failure details', C.red))
    for _, failure in ipairs(failures) do
      emit('  ' .. C.bold .. failure.name .. C.reset)
      emit('    ' .. C.red .. indent(failure.message, '    ') .. C.reset)
      if failure.trace and failure.trace ~= '' then
        emit('    ' .. C.gray .. indent(failure.trace, '    ') .. C.reset)
      end
    end
  end

  emit(string.format('STRDL_TEST_RESULT passed=%d failed=%d total=%d', passed, failed, total))

  if failed > 0 then
    io.flush()
    vim.cmd('cq 1')
  end
end

return M
