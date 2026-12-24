---@module 'data.util.number'
--- Text of a number leaf for `lines`/`keys` display (and so for `filter`, which
--- matches on those lines). `tostring` keeps 14 digits under LuaJIT, so a long
--- ID would be shown rounded without a word.

local json_encode = require("lib.lua.json.encode")

--- Spell a number as `compact` does. Where the encoder refuses it (an integer
--- between 2^53 and 2^64 that a double does not hold exactly) show all digits
--- and say so; NaN and the infinities keep Lua's own spelling.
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
  return ("%.17g (not exact)"):format(n)
end
