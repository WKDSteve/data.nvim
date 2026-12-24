---@module 'data.format.yaml'
--- Thin adapter over `lib.lua.yaml` + `lib.lua.tables.path_flatten` for
--- data.nvim's YAML render modes. Pure Lua underneath -- unlike
--- `format/json.lua`, YAML decode/encode never touch `vim.json`.
---
--- No `compact` action: `lib.lua.yaml`'s subset has no flow style (`{}`/
--- `[]` inline collections -- see that module's own doc comment), so there
--- is no single-line form to produce. Unlike JSON, where "compact" is just
--- the same value written without whitespace, a YAML "compact" would need a
--- representation this decoder cannot read back.

local yaml = require("lib.lua.yaml")
local oneline = require("data.util.oneline")
local number = require("data.util.number")
local spelling = require("data.util.spelling")
local tables = require("lib.lua.tables")
local null = require("lib.lua.null")

local M = {}

---@internal
--- Render a leaf value for `lines`/`keys` display -- same rules as
--- `data.format.json`'s identical helper (kept separate rather than shared,
--- since the two formats' notion of a "table leaf" fragment differs: JSON
--- vs. YAML encoding of the same empty/scalar value).
---@param v any
---@param spelled? string # how the source wrote a number
---@return string
local function display(v, spelled)
  if null.is_null(v) then
    return "null"
  end
  local t = type(v)
  if t == "string" then
    return oneline.escape(v)
  end
  if t == "table" then
    if next(v) == nil then
      -- `yaml.encode({})` returns "" (an empty document, correct at the top
      -- level -- see that module's own doc comment), which would otherwise
      -- render an empty nested object/array leaf as a blank string here,
      -- indistinguishable from an actual empty-string leaf value.
      return "{}"
    end
    return oneline.escape((yaml.encode(v)) or vim.inspect(v))
  end
  if t == "number" then
    return number(v, spelled)
  end
  return tostring(v)
end

--- Decode a YAML string into a Lua value.
---@param text string
---@return any decoded
---@return string|nil err
function M.decode(text)
  -- YAML forbids tabs in the indentation. An older lib.nvim does not refuse them: it drops the
  -- parent key and moves the child to the root, so the check is made here as well.
  local lineno = 0
  for line in (text .. "\n"):gmatch("(.-)\n") do
    lineno = lineno + 1
    if line:find("^ *\t") and not line:find("^%s*$") and not line:find("^%s*#") then
      return nil, "tab in the indentation at line " .. lineno
    end
  end
  return yaml.simple_parse(text)
end

--- Whether the decoded text had comments, which no rewrite can carry over. `lib.lua.yaml` notes
--- that on the root table's metatable; an older lib.nvim notes nothing (and encodes without them).
---@param value any
---@return boolean
function M.has_comments(value)
  local meta = type(value) == "table" and getmetatable(value)
  return (meta and meta.__yaml_comments) == true
end

--- Render a decoded value in one of data.nvim's YAML modes.
---
--- `pretty` and `sort` are identical, for the same reason as
--- `data.format.json`: `simple_parse` doesn't preserve the source's key
--- order, and `lib.lua.yaml.encode` sorts keys by default.
---@param value any
---@param mode Data.RenderMode
---@param opts? Data.RenderOpts
---@return string[]|nil lines
---@return string|nil err
function M.render(value, mode, opts)
  opts = opts or {}

  if mode == "pretty" or mode == "sort" then
    local indent = opts.indent
    if type(indent) ~= "number" or indent < 1 then
      indent = 2
    end
    local str, err = yaml.encode(value, { indent = indent, drop_comments = opts.drop_comments })
    if not str then
      return nil, err
    end
    if str == "" then
      return {}, nil
    end
    return vim.split(str, "\n", { plain = true }), nil
  end

  if mode == "lines" or mode == "keys" then
    local items, err = tables.path_flatten(value, { sep = opts.sep })
    if not items then
      return nil, err
    end
    local out = {}
    if #items > 0 then
      -- Pre-size the array part: `items`'s length is already known, so
      -- there's no reason to let the fill loop below grow `out` by
      -- repeated reallocation for a large flattened document.
      out[#items] = false
    end
    local spelled = (mode == "lines") and spelling.leaves(value) or {}
    for i, item in ipairs(items) do
      out[i] = (mode == "keys") and item.path
        or (item.path .. ": " .. display(item.value, spelled[i]))
    end
    return out, nil
  end

  return nil,
    ("unknown YAML render mode: %s (compact is not supported -- see this module's doc comment)"):format(
      tostring(mode)
    )
end

---@type Data.Formatter
return M
