local M = {}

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
    print('PASS ' .. name)
  else
    print('FAIL ' .. name .. ': ' .. tostring(err))
    error(err, 0)
  end
end

return M
