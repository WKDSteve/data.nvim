---@module 'data.util.spelling'
--- How a number was written in the source. A Lua double cannot say that
--- (`1234567890123456789`, `0x1A`, `1.10`), so a decoder that keeps it puts
--- `{ value, text }` per key into the `__yaml_raw` field of the table's
--- metatable. `lib.lua.yaml` does that itself, and its encoder writes the text
--- back. `data.util.json_numbers` does it for JSON, and marks the texts whose
--- value the encoder can write in its own way with `plain`.

local M = {}

---@internal
---@param t table
---@return boolean
local function is_array_like(t)
  local i = 0
  for _ in pairs(t) do
    i = i + 1
    if t[i] == nil then
      return false
    end
  end
  return true
end

--- The source text of `tbl[key]`, or nil when none was kept or the value is no
--- longer the one that was read.
---@param tbl table
---@param key any
---@return string|nil text
---@return boolean|nil plain # see the module's doc comment
function M.of(tbl, key)
  local meta = getmetatable(tbl)
  local raws = type(meta) == "table" and meta.__yaml_raw
  local raw = raws and raws[key]
  if raw and type(raw.value) == "number" and raw.value == tbl[key] and raw.text ~= "" then
    return raw.text, raw.plain
  end
  return nil
end

--- The source texts of the leaves of `value`, numbered in the order
--- `lib.lua.tables.path_flatten` visits them (see `data.filter.tree`, which
--- relies on the same order).
---@param value any
---@return table<integer, string> texts
---@return table<integer, true> plain # the leaves whose text only differs in spelling from what the encoder writes
function M.leaves(value)
  local out, plain, n = {}, {}, 0
  local function walk(v, text, is_plain)
    if type(v) ~= "table" or next(v) == nil then
      n = n + 1
      out[n] = text
      plain[n] = is_plain or nil
      return
    end
    local keys = {}
    if is_array_like(v) then
      for i = 1, #v do
        keys[i] = i
      end
    else
      for k in pairs(v) do
        keys[#keys + 1] = k
      end
      table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
      end)
    end
    for _, k in ipairs(keys) do
      walk(v[k], M.of(v, k))
    end
  end
  walk(value, nil)
  return out, plain
end

return M
