---@module 'data.util.json_numbers'
--- Keeps the spelling of JSON numbers. A Lua double does not say whether the
--- source wrote `1.10` or `1.1`, `1.0` or `1`, `1e3` or `1000`, and it rounds
--- what does not fit (`0.12345678901234567890`, `1e-400`, an integer beyond
--- 2^53). So the source text of every number the encoder would write otherwise is
--- kept beside the value (see `data.util.spelling`) and put back in when the
--- document is written. The value itself stays the one the decoder read.
---
--- The walk through the text also finds what the decoder reads without a word
--- although it cannot be written back (`Data.JsonProblem`).

local json_encode = require("lib.lua.json.encode")
local oneline = require("data.util.oneline")
local spelling = require("data.util.spelling")

local M = {}

local LIMIT = 2 ^ 53

---@internal
---@type table<string, true>
local WORDS = { ["true"] = true, ["false"] = true, null = true }

---@internal
--- Whether `text` is a whole number every encoder writes in just this way.
---@param text string
---@return boolean
local function is_plain_integer(text)
  return #text <= 15 and (text == "0" or text:find("^%-?[1-9]%d*$") ~= nil)
end

---@internal
--- Whether `text` is a number by the grammar of JSON.
---@param text string
---@return boolean
local function is_number(text)
  if is_plain_integer(text) then
    return true
  end
  local int, rest = text:match("^%-?(%d+)(.*)$")
  if not int or (#int > 1 and int:byte() == 48) then
    return false
  end
  return (rest:gsub("^%.%d+", ""):gsub("^[eE][-+]?%d+$", "")) == ""
end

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
--- Whether the encoder writes `value` as `token`. The first two answers are
--- shortcuts for the common decimals: `%.14g`, which is `tostring`, agrees with
--- the encoder for up to 14 digits without an exponent.
---@param value number
---@param token string # a JSON number read as `value`
---@return boolean
local function is_written_as(value, token)
  if token:find("%.%d*0$") then
    return false
  end
  if tostring(value) == token and not token:find("e", 1, true) then
    return true
  end
  return json_encode(value) == token
end

---@internal
--- Keep `token` as the source text of the number `tbl[key]`. Every token of the
--- text comes through here, in order: where a key comes twice, the last one
--- replaces what the earlier ones left.
---@param tbl table|false # false: the decoder dropped this container
---@param key any
---@param token string
---@param big_ones { tbl: table, key: any, raw: table }[] # numbers to put in after the walk
local function remember(tbl, key, token, big_ones)
  local value = tbl and tbl[key]
  if type(value) ~= "number" then
    return
  end
  ---@cast tbl table
  local meta = getmetatable(tbl)
  local raws = meta and meta.__yaml_raw
  if raws and raws[key] then
    raws[key] = nil
  end
  if is_plain_integer(token) then
    return
  end
  local big = too_big(token)
  if not big and (not is_number(token) or is_written_as(value, token)) then
    return
  end
  if not raws then
    raws = {}
    setmetatable(tbl, { __yaml_raw = raws })
  end
  -- The decoder clamps an integer beyond 2^63 to another number.
  local raw = { value = big and tonumber(token) or value, text = token, plain = not big }
  raws[key] = raw
  if big then
    big_ones[#big_ones + 1] = { tbl = tbl, key = key, raw = raw }
  end
end

---@internal
--- The position after the string that starts at `at`.
---@param text string
---@param at integer
---@return integer
local function after_string(text, at)
  local i = at + 1
  while true do
    local stop = text:find('["\\]', i)
    if not stop then
      return #text + 1
    end
    if text:byte(stop) == 34 then
      return stop + 1
    end
    i = stop + 2
  end
end

---@internal
---@param text string
---@param at integer
---@return integer
local function line_of(text, at)
  local _, breaks = text:sub(1, at - 1):gsub("\n", "\n")
  return breaks + 1
end

--- Something in a JSON text that writing the decoded value back would lose.
---@class Data.JsonProblem
---@field kind "key"|"number"|"nul" # a key that comes twice, a number JSON does not allow, a NUL character
---@field path string # where it is, as `lines` spells paths; "" at the top level
---@field line integer # line of the text, from 1
---@field first? integer # "key": line of the first key of that name
---@field token? string # "number": the source text

---@internal
--- Go through `text` (which the decoder accepted) and `holder[1]`, the value it
--- gave, side by side, and keep the spelling of the numbers.
---@param text string
---@param holder table
---@return Data.JsonProblem|nil problem # the first one
local function scan(text, holder)
  -- The containers around `pos`: the decoded table, the key or index reached
  -- in it, whether it is an object.
  local tables, keys, objects = { holder }, { 0 }, { false }
  local depth, pos = 1, 1
  local want_key = false
  -- Per open object the keys so far, with their positions.
  local seen = {}
  local problem
  local big_ones = {}

  while true do
    local at = text:find("[^%s,:]", pos)
    if not at then
      break
    end
    local c = text:byte(at)
    if want_key and c == 34 then
      pos = after_string(text, at)
      local key = text:sub(at + 1, pos - 2)
      if key:find("\\", 1, true) then
        key = vim.json.decode(text:sub(at, pos - 1))
      end
      keys[depth] = key
      want_key = false
      if not problem then
        local names = seen[depth]
        if names[key] then
          problem = {
            kind = "key",
            path = table.concat(keys, ".", 2, depth),
            line = line_of(text, at),
            first = line_of(text, names[key]),
          }
        end
        names[key] = at
      end
    elseif c == 125 or c == 93 then -- } ]
      depth = depth - 1
      pos = at + 1
      want_key = objects[depth]
    else
      if not objects[depth] then
        keys[depth] = keys[depth] + 1
      end
      if c == 34 then
        pos = after_string(text, at)
        want_key = objects[depth]
      elseif c == 123 or c == 91 then -- { [
        local outer = tables[depth]
        local inner = outer and outer[keys[depth]]
        depth = depth + 1
        tables[depth] = type(inner) == "table" and inner or false
        keys[depth] = 0
        objects[depth] = c == 123
        seen[depth] = c == 123 and {} or nil
        pos = at + 1
        want_key = objects[depth]
      else
        local token = text:match("^[%w%+%-%.]+", at)
        if not token then
          -- A NUL character: the decoder read no further.
          problem = problem or { kind = "nul", path = "", line = line_of(text, at) }
          break
        end
        pos = at + #token
        remember(tables[depth], keys[depth], token, big_ones)
        if not (problem or WORDS[token] or is_number(token)) then
          problem = {
            kind = "number",
            path = table.concat(keys, ".", 2, depth),
            line = line_of(text, at),
            token = token,
          }
        end
        want_key = objects[depth]
      end
    end
  end

  -- Only now: a later key of the same name may have taken the place of the number.
  for _, big in ipairs(big_ones) do
    if getmetatable(big.tbl).__yaml_raw[big.key] == big.raw then
      big.tbl[big.key] = big.raw.value
    end
  end
  return problem
end

--- What `decode` found out about a text besides its value.
---@class Data.JsonNotes
---@field spelled? string # the text is a single number, which the encoder would write otherwise
---@field problem? Data.JsonProblem

--- `decode(text)`, with the source spelling of the numbers kept.
---@param text string
---@param decode fun(text: string): any, string|nil
---@return any value
---@return string|nil err
---@return Data.JsonNotes|nil notes
function M.decode(text, decode)
  local value, err = decode(text)
  if err then
    return nil, err
  end
  local holder = { value }
  local problem = scan(text, holder)
  local spelled = type(value) == "number" and spelling.of(holder, 1) or nil
  if spelled and too_big(spelled) then
    return nil, "a single number beyond 2^53 cannot be kept exactly"
  end
  return value, nil, { spelled = spelled, problem = problem }
end

--- `problem` in words.
---@param problem Data.JsonProblem
---@param offset integer # lines in front of the decoded text
---@return string
function M.describe(problem, offset)
  local line, path = problem.line + offset, oneline.escape(problem.path)
  if problem.kind == "nul" then
    return ("line %d: a NUL character; the text behind it is not read"):format(line)
  end
  if problem.kind == "number" then
    local at = path == "" and "" or (' (key "%s")'):format(path)
    return ("line %d: %s is not a JSON number%s"):format(line, problem.token, at)
  end
  return ('line %d: duplicate key "%s" (first on line %d); only its last value is read'):format(
    line,
    path,
    problem.first + offset
  )
end

---@internal
--- The JSON spelling of the number `n`, which its source (JSON or YAML) wrote
--- as `source`; nil when the encoder can write it.
---@param n number
---@param source string
---@return string|nil json
---@return string|nil err # JSON has no form for `source`, and the encoder would change the number
local function kept(n, source)
  local json = as_json(source)
  if json and tonumber(json) == n then
    return not is_plain_integer(json) and json or nil
  end
  if too_big(source) then
    return nil, ("cannot write %s as a JSON number without changing it"):format(source)
  end
  return nil
end

--- `encode(value)`, with the numbers written as their source wrote them (a JSON
--- or a YAML document).
---@param value any
---@param encode fun(value: any): string|nil, string|nil
---@param spelled? string # the source text of `value`, when that is a single number
---@return string|nil text
---@return string|nil err
function M.encode(value, encode, spelled)
  if type(value) == "number" and spelled then
    return as_json(spelled), nil
  end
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
        if source then
          local json, err = kept(v, source)
          problem = problem or err
          if json then
            numbers[#numbers + 1] = json
            new = "\1" .. mark .. #numbers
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

---@internal
--- The decimal number `text` stands for, spelled in one way only.
---@param text string # a JSON number
---@return string
local function decimal(text)
  local sign, int, frac, exp = text:match("^(%-?)(%d+)%.?(%d*)[eE]?([-+]?%d*)$")
  local digits = (int .. frac):gsub("^0+", "")
  local short = digits:gsub("0+$", "")
  if short == "" then
    return "0"
  end
  return ("%s%se%.0f"):format(sign, short, (tonumber(exp) or 0) - #frac + #digits - #short)
end

---@internal
--- Whether YAML gets the number as the encoder writes it. Many YAML 1.1 readers
--- take `1e3` for a string, so an exponent is written out where the encoder can do
--- that without changing the number (not for `1e-400` or `1e-7`).
---@param n number
---@param text string
---@return boolean
local function respell_for_yaml(n, text)
  if not text:find("[eE]") or too_big(text) then
    return false
  end
  local written = json_encode(n)
  return written ~= nil and not written:find("e", 1, true) and decimal(written) == decimal(text)
end

--- Prepare a decoded JSON document for the YAML encoder (changes `value`).
---@param value any
---@param spelled? string # the source text of `value`, when that is a single number
---@return string|nil spelled # what is left of it
function M.for_yaml(value, spelled)
  if type(value) == "number" then
    return spelled and not respell_for_yaml(value, spelled) and spelled or nil
  end
  local function walk(tbl)
    local meta = getmetatable(tbl)
    for key, raw in pairs(meta and meta.__yaml_raw or {}) do
      if respell_for_yaml(raw.value, raw.text) then
        meta.__yaml_raw[key] = nil
      end
    end
    for _, v in pairs(tbl) do
      if type(v) == "table" then
        walk(v)
      end
    end
  end
  if type(value) == "table" then
    walk(value)
  end
  return nil
end

return M
