---@module 'data.util.flow_empties'
--- Keeps the empty containers of a JSON document through the YAML encoder. It
--- writes an empty table as nothing at all, and a key or list item without a
--- value reads back as `null`. YAML has the flow forms `{}` and `[]` for them,
--- so a stand-in string is encoded and replaced afterwards.

local json_encode = require("lib.lua.json.encode")
local null = require("lib.lua.null")

local M = {}

---@param value any # a decoded JSON document
---@return any prepared # a copy where it holds empty containers, else `value`
---@return fun(lines: string[]): string[] restore # puts `{}`/`[]` into the encoded lines
function M.prepare(value)
  local mark = ("data-nvim-empty-%.0f-"):format(vim.uv.hrtime())
  local found = false

  local function walk(tbl)
    local copy
    for k, v in pairs(tbl) do
      local new = v
      if type(v) == "table" and not null.is_null(v) then
        if next(v) == nil then
          new = mark .. (json_encode(v) == "{}" and "map" or "list")
          found = true
        else
          new = walk(v)
        end
      end
      if not rawequal(new, v) then
        if not copy then
          copy = {}
          for ck, cv in pairs(tbl) do
            copy[ck] = cv
          end
          -- the spellings of the numbers live there
          setmetatable(copy, getmetatable(tbl))
        end
        copy[k] = new
      end
    end
    return copy or tbl
  end

  local prepared = type(value) == "table" and walk(value) or value

  local function restore(lines)
    if not found then
      return lines
    end
    for i, line in ipairs(lines) do
      lines[i] = line:gsub(vim.pesc(mark) .. "(%a+)", { map = "{}", list = "[]" })
    end
    return lines
  end

  return prepared, restore
end

return M
