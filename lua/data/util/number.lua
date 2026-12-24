---@module 'data.util.number'
--- Text of a number leaf for `lines`/`keys` display (and so for `filter`, which
--- matches on those lines). `tostring` keeps 14 digits under LuaJIT, so a long
--- ID would be shown rounded without a word.

local json_encode = require("lib.lua.json.encode")

--- Spell a number as `compact` does. Where the encoder refuses it (a magnitude
--- above 2^53 up to 2^64, always a whole number there) show all digits of the
--- double and say that it is not exact; NaN and the infinities keep Lua's own
--- spelling. `%.0f`, not `%.17g`: the latter turns to an exponent from 1e17 on,
--- which is where 64-bit IDs live.
---@param n number
---@return string
return function(n)
  local text = json_encode(n)
  if text then
    return text
  end
  if n ~= n or n == math.huge or n == -math.huge then
    return tostring(n)
  end
  return ("%.0f (not exact)"):format(n)
end
