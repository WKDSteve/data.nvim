---@module 'data.util.json_numbers'
--- Keeps JSON numbers a double cannot hold. `vim.json.decode` rounds an integer
--- beyond 2^53 and clamps one beyond 2^63 to another number, without a word.
--- So such a number is taken out of the text before decoding, its digits are
--- kept beside the value (see `data.util.spelling`), and they are put back in
--- when the document is written.

local spelling = require("data.util.spelling")

local M = {}

local LIMIT = 2 ^ 53

---@internal
--- Whether the number written as `text` may not survive as a double. Words
--- (`Infinity`, `NaN`) are not numbers with digits to keep.
---@param text string
---@return boolean
local function too_big(text)
  local n = text:find("^[-+]?%.?%d") and tonumber(text)
  return n ~= nil and math.abs(n) >= LIMIT
end

---@internal
--- `text` as a JSON number, or nil when JSON has no way to write it (`0x1F`,
--- `Infinity`). A plus sign, leading zeros and a bare dot (`.5e20`, `5.e20`,
--- both fine in YAML) are respelled, the digits stay.
---@param text string
---@return string|nil
local function as_json(text)
  local sign, body = text:match("^([-+]?)(.*)$")
  body = body:gsub("^%.", "0."):gsub("%.$", ""):gsub("%.([eE])", "%1")
  local int, rest = body:match("^(%d+)(.*)$")
  if not int then
    return nil
  end
  local tail = rest:gsub("^%.%d+", ""):gsub("^[eE][-+]?%d+$", "")
  if tail ~= "" then
    return nil
  end
  return (sign == "-" and "-" or "") .. int:gsub("^0+(%d)", "%1") .. rest
end

---@internal
--- Prefix of the strings that stand in for numbers. It starts with a control
--- character and carries the clock, so that no document holds it by chance.
---@return string
local function marker()
  return ("data.nvim:%.0f:"):format(vim.uv.hrtime())
end

---@internal
--- Replace every too big number outside a string of `text` (valid JSON) by a
--- marker string.
---@param text string
---@param mark string
---@return string substituted
---@return string[] numbers # source text of marker `i`
local function take_out(text, mark)
  local parts, numbers = {}, {}
  local copied, pos = 1, 1
  while true do
    local at = text:find('["%w%+%-%.]', pos)
    if not at then
      break
    end
    if text:sub(at, at) == '"' then
      local i = at + 1
      while true do
        local stop = text:find('["\\]', i)
        if not stop or text:sub(stop, stop) == '"' then
          pos = (stop or #text) + 1
          break
        end
        i = stop + 2
      end
    else
      local token = text:match("^[%w%+%-%.]+", at)
      pos = at + #token
      if too_big(token) then
        numbers[#numbers + 1] = token
        parts[#parts + 1] = text:sub(copied, at - 1)
        parts[#parts + 1] = ('"\\u0001%s%d"'):format(mark, #numbers)
        copied = pos
      end
    end
  end
  parts[#parts + 1] = text:sub(copied)
  return table.concat(parts), numbers
end

--- `decode(text)`, with the source digits of too big numbers kept.
---@param text string
---@param decode fun(text: string): any, string|nil
---@return any value
---@return string|nil err
function M.decode(text, decode)
  -- The text as it is goes first: its errors name the right places.
  local value, err = decode(text)
  if err then
    return nil, err
  end
  local mark = marker()
  local substituted, numbers = take_out(text, mark)
  if #numbers == 0 then
    return value, nil
  end
  if type(value) ~= "table" then
    return nil, "a single number beyond 2^53 cannot be kept exactly"
  end
  value, err = decode(substituted)
  if err then
    return nil, err
  end

  local prefix = "\1" .. mark
  local function restore(tbl)
    local raws = {}
    for k, v in pairs(tbl) do
      if type(v) == "table" then
        restore(v)
      elseif type(v) == "string" and v:sub(1, #prefix) == prefix then
        local source = numbers[tonumber(v:sub(#prefix + 1))]
        raws[k] = { value = tonumber(source), text = source }
      end
    end
    if next(raws) == nil then
      return
    end
    for k, raw in pairs(raws) do
      tbl[k] = raw.value
    end
    setmetatable(tbl, { __yaml_raw = raws })
  end
  restore(value)
  return value, nil
end

--- `encode(value)`, with too big numbers written as their source wrote them
--- (from a JSON or a YAML document).
---@param value any
---@param encode fun(value: any): string|nil, string|nil
---@return string|nil text
---@return string|nil err
function M.encode(value, encode)
  local mark = marker()
  local numbers, problem = {}, nil

  -- Only the tables on the way to such a number are copied; every other one
  -- goes to the encoder as it is (an empty `{}` is told from `[]` by its
  -- metatable).
  local function walk(tbl)
    local copy
    for k, v in pairs(tbl) do
      local new = v
      if type(v) == "table" then
        new = walk(v)
      elseif type(v) == "number" then
        local source = spelling.of(tbl, k)
        if source and too_big(source) then
          local json = as_json(source)
          if json then
            numbers[#numbers + 1] = json
            new = "\1" .. mark .. #numbers
          else
            problem = problem
              or ("cannot write %s as a JSON number without changing it"):format(source)
          end
        end
      end
      if not rawequal(new, v) then
        if not copy then
          copy = {}
          for ck, cv in pairs(tbl) do
            copy[ck] = cv
          end
        end
        copy[k] = new
      end
    end
    return copy or tbl
  end

  local prepared = type(value) == "table" and walk(value) or value
  if problem then
    return nil, problem
  end
  local text, err = encode(prepared)
  if not text or #numbers == 0 then
    return text, err
  end
  local pattern = '"\\u0001' .. mark:gsub("%.", "%%.") .. '(%d+)"'
  return (text:gsub(pattern, function(i)
    return numbers[tonumber(i)]
  end))
end

return M
