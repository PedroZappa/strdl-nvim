--- Human-visible probe for labelled-pattern evaluation.
---
--- Loaded by the opt-in label-evaluation wizard with `:luafile`. Reads
--- `STRDL_LABEL_MODE` and `STRDL_ROOT` from the environment, starts the hidden
--- runtime, grants this session's audio consent, evaluates the current buffer a
--- bounded number of times, and prints `LABEL_WALK` observation lines. The
--- `health` mode only reports state and starts nothing. No install, download or
--- build happens here; the operator supplies the prepared environment.
---@module 'tests.integration.label_eval_probe'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local strdl = require('strdl')

local mode = os.getenv('STRDL_LABEL_MODE') or 'health'
local bufnr = vim.api.nvim_get_current_buf()
local before_lines = vim.api.nvim_buf_line_count(bufnr)

--- Bound a diagnostic string for a one-line observation.
---@param value any Raw message or error text.
---@return string Truncated single-line text.
---@private
local function short(value)
  local text = tostring(value or '-'):gsub('[\r\n]+', ' ')
  if #text > 120 then
    return text:sub(1, 117) .. '...'
  end
  return text
end

--- Print one bounded observation line for the operator and result log.
---@param fields string[] Preformatted `key=value` fields.
---@return nil Nothing; the function writes one line with `print`.
---@private
local function log_line(fields)
  print('LABEL_WALK mode=' .. mode .. ' ' .. table.concat(fields, ' '))
end

--- Print one structured error as an observation line.
---@param stage string Stage that failed: start, audio or eval.
---@param err table|nil Structured error from the plugin.
---@param index number|nil Evaluation position, when the stage is eval.
---@param count number|nil Planned evaluation count, when the stage is eval.
---@return nil Nothing; the function writes one observation line.
---@private
local function report_error(stage, err, index, count)
  local fields = {
    'ok=false',
    'stage=' .. stage,
    'code=' .. tostring(err and err.code or 'none'),
    'err=' .. short(err and err.message or 'no message'),
  }
  if index then
    fields[#fields + 1] = 'eval=' .. tostring(index) .. '/' .. tostring(count)
  end
  log_line(fields)
end

--- Run a callback on Neovim's main loop when a control callback is fast.
---
--- Runtime control replies arrive through `vim.system` in a fast event context
--- where buffer APIs such as `nvim_buf_is_valid` are forbidden. `strdl.eval`
--- and the final line count both need the main loop.
---@param fn fun() Work requiring the main loop.
---@return nil Nothing; the work runs immediately or via `vim.schedule`.
---@private
local function on_main_loop(fn)
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
  else
    fn()
  end
end

--- Run a bounded number of whole-buffer evaluations in sequence.
---@param count number Number of evaluations to dispatch.
---@param done fun() Called after the last evaluation settles.
---@return nil Nothing; the function drives asynchronous eval callbacks.
---@private
local function run_evals(count, done)
  local index = 0
  --- Dispatch the next evaluation, or finish when the count is reached.
  ---@return nil Nothing; the function drives the callback chain.
  ---@private
  local function next_eval()
    index = index + 1
    if index > count then
      on_main_loop(done)
      return
    end
    on_main_loop(function()
      strdl.eval({ bufnr = bufnr, scope = 'buffer' }, function(err, result)
        if err then
          report_error('eval', err, index, count)
        else
          log_line({
            'ok=true',
            'eval=' .. tostring(index) .. '/' .. tostring(count),
            'reason=' .. tostring(result and result.reason or '-'),
          })
        end
        next_eval()
      end)
    end)
  end
  next_eval()
end

log_line({ 'stage=loaded', 'root=' .. short(root) })

if mode == 'health' then
  local info = strdl.info() or {}
  local runtime = type(info.runtime) == 'table' and info.runtime or {}
  log_line({
    'state=' .. tostring(runtime.state or '-'),
    'provider=' .. tostring(runtime.provider or '-'),
    'lines=' .. tostring(before_lines),
  })
  return
end

strdl.start({}, function(start_err)
  if start_err then
    report_error('start', start_err, nil, nil)
    return
  end
  strdl.grant_autoplay(function(audio_err)
    if audio_err then
      report_error('audio', audio_err, nil, nil)
      return
    end
    local count = mode == 'stress' and 3 or (mode == 'reeval' and 2 or 1)
    run_evals(count, function()
      local after_lines = vim.api.nvim_buf_line_count(bufnr)
      log_line({
        'lines=' .. tostring(before_lines) .. '->' .. tostring(after_lines),
        'buffer_unchanged=' .. tostring(before_lines == after_lines),
      })
      strdl.stop(function(stop_err)
        log_line({ 'stopped=' .. tostring(stop_err == nil) })
      end)
    end)
  end)
end)
