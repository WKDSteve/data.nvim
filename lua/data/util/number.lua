---@module 'data.util.number'
--- Text of a number leaf for `lines`/`keys` display (and so for `filter`, which
--- matches on those lines). These lines are written into buffers and registers,
--- so the text is the number and nothing else: a remark behind it would turn it
--- into a string when a YAML scope is read again. `tostring` keeps 14 digits
--- under LuaJIT, so a long ID would be shown rounded.

local json_encode = require("lib.lua.json.encode")

--- The source spelling where there is one (see `data.util.spelling`), else the
--- spelling `compact` uses. Where the encoder refuses a number (a magnitude
--- above 2^53 up to 2^64, always a whole number there) all digits of the double
--- are shown; NaN and the infinities keep Lua's own spelling. `%.0f`, not
--- `%.17g`: the latter turns to an exponent from 1e17 on.
---@param n number
---@param spelled? string
---@return string
return function(n, spelled)
  if spelled then
    return spelled
  end
  local text = json_encode(n)
  if text then
    return text
  end
  if n ~= n or n == math.huge or n == -math.huge then
    return tostring(n)
  end
  return ("%.0f"):format(n)
end
