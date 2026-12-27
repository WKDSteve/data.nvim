---@module 'data.format.xml'
--- Thin adapter over `lib.lua.xml` + `lib.lua.tables.path_flatten` for
--- data.nvim's XML render modes. Pure Lua underneath, same as
--- `format/yaml.lua` -- neither format's decode/encode touches `vim.json`.
---
--- `lines`/`keys` flatten the RAW decoded element tree
--- (`{tag, attrs, children}` -- see `lib.lua.xml`'s own doc comment), not a
--- JSON-like objectification of the XML document. A path therefore looks
--- like `children.1.attrs.id`, not `user.id` -- mechanical, but faithful to
--- the actual decoded shape, and consistent with this repo's stance of not
--- guessing a schema-dependent mapping (see docs/architecture.md).

local xml = require("lib.lua.xml")
local oneline = require("data.util.oneline")
local tables = require("lib.lua.tables")

local M = {}

---@internal
--- Render a leaf value for `lines`/`keys` display. Unlike JSON/YAML, an XML
--- leaf is never a "generic value" in the JSON-value sense -- it's either a
--- plain string (a tag name, an attribute value, a text node) or an empty
--- `attrs`/`children` table, which has no XML representation of its own
--- (`lib.lua.xml.encode` only knows how to encode a whole `{tag, ...}`
--- element, not an arbitrary bare table).
---@param v any
---@return string
local function display(v)
  if type(v) == "string" then
    return oneline.escape(v)
  end
  if type(v) == "table" then
    return oneline.escape(vim.inspect(v))
  end
  return tostring(v)
end

---@internal
--- The position after the markup declaration (`<!DOCTYPE ...>`) that starts at `at`.
---@param text string
---@param at integer
---@return integer
local function after_declaration(text, at)
  local depth = 0
  for pos, c in text:gmatch("()([<>])") do
    if pos >= at then
      depth = depth + (c == "<" and 1 or -1)
      if depth == 0 then
        return pos + 1
      end
    end
  end
  return #text + 1
end

---@internal
--- Where the root element starts, read the way `lib.lua.xml.decode` reads what is in front of it.
---@param text string
---@return integer
local function root_start(text)
  local pos = text:find("%S") or 1
  if text:sub(pos, pos + 1) == "<?" then
    pos = text:find("?>", pos, true) + 2
  end
  while true do
    pos = text:find("%S", pos) or #text + 1
    if text:sub(pos, pos + 3) == "<!--" then
      pos = text:find("-->", pos, true) + 3
    elseif text:sub(pos, pos + 1) == "<!" then
      pos = after_declaration(text, pos)
    else
      return pos
    end
  end
end

---@internal
--- Whether there is a comment from `pos` on; `<!--` inside a CDATA section is text.
---@param text string
---@param pos integer
---@return boolean
local function comment_from(text, pos)
  while true do
    local at = text:find("<!", pos, true)
    if not at then
      return false
    end
    if text:sub(at, at + 3) == "<!--" then
      return true
    end
    local stop = text:find("]]>", at, true)
    pos = stop and stop + 3 or #text + 1
  end
end

---@internal
---@type table<string, true>
local ENTITIES = { amp = true, lt = true, gt = true, quot = true, apos = true }

---@internal
--- The first reference from `pos` on that the decoder cannot resolve. It stays text then, and the
--- encoder escapes its `&`: the document would say something else.
---@param text string
---@param pos integer
---@return { line: integer, reference: string }|nil
local function unresolved_from(text, pos)
  -- comments and CDATA sections hold no references; their line breaks stay for the line number
  local function blank(part)
    return (part:gsub("[^\n]", ""))
  end
  local head, body = text:sub(1, pos - 1), text:sub(pos)
  body = body:gsub("<!%-%-.-%-%->", blank):gsub("<!%[CDATA%[.-%]%]>", blank)
  for at, name in body:gmatch("()&([^%s&;<]+);") do
    if not (ENTITIES[name] or name:find("^#%d+$") or name:find("^#[xX]%x+$")) then
      local _, breaks = (head .. body:sub(1, at - 1)):gsub("\n", "")
      return { line = breaks + 1, reference = "&" .. name .. ";" }
    end
  end
  return nil
end

--- `text` with every literal tab and line break inside an attribute value turned into a space (a CR LF
--- pair into one), as XML's attribute-value normalization reads it. One written as a character
--- reference (`&#10;`) is not literal and stays. `lib.lua.xml.decode` does not do this, and without
--- it the two cannot be told apart once decoded. `text` must already have decoded without error.
---@param text string
---@param pos integer # where the root element starts
---@return string
local function normalize_attr_space(text, pos)
  local out, done = {}, 1
  while true do
    local lt = text:find("<", pos, true)
    if not lt then
      break
    end
    if text:sub(lt, lt + 3) == "<!--" then
      pos = select(2, text:find("-->", lt + 4, true)) + 1
    elseif text:sub(lt, lt + 8) == "<![CDATA[" then
      pos = select(2, text:find("]]>", lt + 9, true)) + 1
    else
      -- a tag: outside its quoted values the first `>` ends it
      local at = text:find("[\"'>]", lt + 1)
      while text:sub(at, at) ~= ">" do
        local close = text:find(text:sub(at, at), at + 1, true)
        local value = text:sub(at + 1, close - 1)
        if value:find("[\t\r\n]") then
          out[#out + 1] = text:sub(done, at)
          out[#out + 1] = (value:gsub("\r\n", " "):gsub("[\t\r\n]", " "))
          done = close
        end
        at = text:find("[\"'>]", close + 1)
      end
      pos = at + 1
    end
  end
  out[#out + 1] = text:sub(done)
  return table.concat(out)
end

--- Decode an XML string into an element tree. What the tree cannot carry is noted on the root's
--- metatable: the text in front of the root element, and whether there are comments behind it.
---@param text string
---@return any decoded
---@return string|nil err
function M.decode(text)
  local root, err = xml.decode(text)
  if not root then
    return nil, err
  end
  local start = root_start(text)
  -- Decoded a second time only when it matters, so an error names a position in the text as given.
  local normalized = normalize_attr_space(text, start)
  if normalized ~= text then
    root = assert(xml.decode(normalized))
  end
  return setmetatable(root, {
    __xml_prolog = (text:sub(1, start - 1):gsub("%s+$", "")),
    __xml_comments = comment_from(text, start),
    __xml_unresolved = unresolved_from(text, start),
  })
end

--- Whether the decoded text has comments that no rewrite can carry over. Those in front of the
--- root element are kept with the prolog.
---@param value any
---@return boolean
function M.has_comments(value)
  local meta = getmetatable(value)
  return (meta and meta.__xml_comments) == true
end

--- The first entity reference in the decoded text that a rewrite would change, or nil.
---@param value any
---@return { line: integer, reference: string }|nil
function M.find_unresolved(value)
  local meta = getmetatable(value)
  return meta and meta.__xml_unresolved
end

---@internal
--- `lines`, behind the XML declaration, DOCTYPE and comments the source had in front of the root.
---@param value any
---@param lines string[]
---@return string[]
local function with_prolog(value, lines)
  local meta = getmetatable(value)
  local prolog = meta and meta.__xml_prolog
  if not prolog or prolog == "" then
    return lines
  end
  return vim.list_extend(vim.split(prolog:gsub("^%s+", ""), "\r?\n"), lines)
end

---@internal
---@type table<string, string>
local ATTR_SPACE = { ["\t"] = "&#9;", ["\n"] = "&#10;", ["\r"] = "&#13;" }

---@internal
--- A tab or line break left in an attribute value of the encoder's output was a character reference
--- in the source (or was set by the caller). Written raw it would read back as a space, so it goes
--- back as a reference. The encoder escapes `<` and `>` everywhere but in its tags, and puts its
--- indentation between them, so inside `<...>` such a character can only be part of a value.
---@param encoded string
---@return string
local function escape_attr_space(encoded)
  return (
    encoded:gsub("<[^<>]*>", function(tag)
      return (tag:gsub("[\t\r\n]", ATTR_SPACE))
    end)
  )
end

--- Render a decoded element tree in one of data.nvim's XML modes.
---
--- `pretty` and `sort` are identical: `lib.lua.xml.encode` already sorts
--- attribute names on every call, and element order is a property of the
--- source document `path_flatten`/this encoder never reorders -- there is
--- nothing left for a dedicated "sort" pass to change.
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
    local str, err = xml.encode.pretty(value, { indent = indent })
    if not str then
      return nil, err
    end
    return with_prolog(value, vim.split(escape_attr_space(str), "\n", { plain = true })), nil
  end

  if mode == "compact" then
    local str, err = xml.encode(value)
    if not str then
      return nil, err
    end
    -- A line break left after the attribute values can only come from a text node, and a buffer line
    -- cannot hold one: as a character reference it reads back as the same content.
    return with_prolog(value, { (escape_attr_space(str):gsub("\n", "&#10;")) }), nil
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
    for i, item in ipairs(items) do
      out[i] = (mode == "keys") and item.path or (item.path .. ": " .. display(item.value))
    end
    return out, nil
  end

  return nil, "unknown XML render mode: " .. tostring(mode)
end

---@type Data.Formatter
return M
