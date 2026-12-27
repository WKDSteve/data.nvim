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

---@internal
--- Length of the quoted scalar that starts `s`, or nil when it is not closed on this line.
---@param s string
---@return integer|nil
local function quoted_length(s)
  local quote = s:sub(1, 1)
  local i = 2
  while i <= #s do
    local c = s:sub(i, i)
    if quote == '"' and c == "\\" then
      i = i + 2
    elseif c ~= quote then
      i = i + 1
    elseif quote == "'" and s:sub(i + 1, i + 1) == "'" then
      i = i + 2
    else
      return i
    end
  end
  return nil
end

---@internal
--- Split the content of a line (list marker already removed) into its key and value.
---@param s string
---@return string|nil key # nil when `s` is not a mapping entry
---@return string value
local function split_entry(s)
  local first = s:sub(1, 1)
  if first == "[" or first == "{" then
    return nil, s
  end
  if first == '"' or first == "'" then
    local len = quoted_length(s)
    local rest = len and s:sub(len + 1):match("^%s*:(.*)$")
    if rest and (rest == "" or rest:find("^%s")) then
      return s:sub(1, len), (rest:gsub("^%s+", ""))
    end
    return nil, s
  end
  local from = 1
  while true do
    local at = s:find(":", from, true)
    if not at or s:sub(1, at):find("%s#") then
      return nil, s
    end
    local after = s:sub(at + 1, at + 1)
    if after == "" or after:find("%s") then
      return s:sub(1, at - 1), (s:sub(at + 1):gsub("^%s+", ""))
    end
    from = at + 1
  end
end

--- Find the first flow collection (`[...]`, `{...}`) or tag (`!...`) of a YAML document.
--- `lib.lua.yaml` reads both as plain text, so the decoded value cannot tell them from a string:
--- the source has to. Quoted scalars, block scalars and comments hold text, not YAML.
---@param text string # a document that `decode` accepted
---@return { line: integer, kind: "flow value"|"tag" }|nil
function M.find_opaque(text)
  local lineno = 0
  local block_column -- lines indented deeper than this belong to a block scalar
  for line in (text .. "\n"):gmatch("(.-)\n") do
    lineno = lineno + 1
    local spaces, content = line:match("^( *)(.-)%s*$")
    local column = #spaces
    if content == "" or (block_column and column > block_column) then
      content = ""
    else
      block_column = nil
      while content:find("^%-%s") do
        local marker = content:match("^%-%s+")
        column, content = column + #marker, content:sub(#marker + 1)
      end
    end

    if content:sub(1, 1) == "#" then
      content = ""
    end

    local key, value = split_entry(content)
    for _, part in ipairs({ key or "", value }) do
      local first = part:sub(1, 1)
      if first == "[" or first == "{" then
        return { line = lineno, kind = "flow value" }
      end
      if first == "!" then
        return { line = lineno, kind = "tag" }
      end
    end
    if value:find("^[|>][-+%d]*$") or value:find("^[|>][-+%d]*%s+#") then
      -- under `- |` the column is that of the value itself, its text may start left of it
      block_column = key and column or #spaces
    end
  end
  return nil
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
    if type(value) == "number" and opts.spelled then
      return { opts.spelled }, nil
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
      local path = oneline.path(item.path, opts.sep)
      out[i] = (mode == "keys") and path or (path .. ": " .. display(item.value, spelled[i]))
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
