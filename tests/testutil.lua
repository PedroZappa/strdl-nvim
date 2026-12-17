--- Minimal headless assertion and reporting harness for strdl.nvim specs.
--
-- Provides strict equality/truthy/membership assertions, per-case execution
-- under `pcall`, coloured PASS/FAIL reporting, aggregate counters and a final
-- summary that drives Neovim's process exit through `vim.cmd('cq 1')` on
-- failure. Colour honours `NO_COLOR` and `STRDL_NO_COLOR`. Counters and failure
-- details live in module-local state and are flushed by `M.finish()`; a
-- machine-readable `STRDL_TEST_RESULT` marker is always emitted for the runner.
---@module 'tests.testutil'

local M = {}

local use_color = os.getenv('NO_COLOR') == nil and os.getenv('STRDL_NO_COLOR') == nil
local esc = string.char(27)

--- Build an ANSI SGR escape prefix, or an empty string when colour is off.
---@param code string ANSI SGR code, for example `'31'` for red.
---@return string The escape prefix when colour is enabled, otherwise `''`.
---@private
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

--- Write a line to stdout and flush it immediately.
--
-- Flushing guarantees the runner's machine-readable markers are not lost when
-- the process exits abruptly.
---@param line any Value coerced with `tostring` before writing.
---@private
---@return nil Nothing; the function acts through side effects.
local function emit(line)
  io.write(tostring(line) .. '\n')
  io.flush()
end

--- Wrap text in a colour prefix and the shared reset suffix.
---@param text string Text to decorate.
---@param color string ANSI prefix from `C`; empty when colour is disabled.
---@return string The decorated text.
---@private
local function tag(text, color)
  return color .. text .. C.reset
end

--- Indent every line after the first in a multiline string.
---@param text any Value coerced with `tostring` before splitting on newlines.
---@param prefix string Indentation inserted after each newline.
---@return string The text with each subsequent line prefixed.
---@private
local function indent(text, prefix)
  local result = tostring(text):gsub('\r?\n', '\n' .. prefix)
  return result
end

--- Assert that two values are strictly equal.
---@param actual any Observed value.
---@param expected any Expected value.
---@param message string|nil Custom failure prefix; defaults to `'values differ'`.
---@throws Error at the caller's level when the values differ.
---@return nil Nothing; the function acts through side effects.
function M.eq(actual, expected, message)
  if actual ~= expected then
    error((message or 'values differ') .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual), 2)
  end
end

--- Assert that a condition is truthy.
---@param condition any Value tested for truthiness.
---@param message string|nil Failure text; defaults to `'assertion failed'`.
---@throws Error at the caller's level when `condition` is false or nil.
---@return nil Nothing; the function acts through side effects.
function M.ok(condition, message)
  if not condition then
    error(message or 'assertion failed', 2)
  end
end

--- Report whether a list contains a value by strict equality.
---@param list table|nil Array to scan; nil is treated as an empty list.
---@param value any Value to find.
---@return boolean True when `value` occurs in `list`.
function M.contains(list, value)
  for _, item in ipairs(list or {}) do
    if item == value then
      return true
    end
  end
  return false
end

--- Execute one named test case and record its result.
--
-- Runs `fn` under `pcall`, emits a colour-coded PASS/FAIL line and updates the
-- module-local counters. On error it records the message and traceback and
-- emits a machine-readable `STRDL_TEST_FAIL` marker for the runner.
---@param name string Human-readable case name used in output and markers.
---@param fn callback Test body invoked with no arguments.
---@return boolean True when the case passed, false when it raised.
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

--- Return a snapshot of the accumulated pass/fail counters.
---@return table Counts with `passed`, `failed` and `total` number fields.
function M.stats()
  return { passed = passed, failed = failed, total = passed + failed }
end

--- Emit the final summary and set the process exit code for the suite.
--
-- Idempotent: later calls are no-ops once a summary has been printed. Always
-- prints a `STRDL_TEST_RESULT` marker. When any case failed it also prints
-- indented failure messages and tracebacks and calls `vim.cmd('cq 1')`.
---@note Mutates Neovim's process exit state when at least one case failed.
---@return nil Nothing; the function acts through side effects.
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
