---@module 'data.util.bom'
--- A UTF-8 byte-order mark in pasted or register text is an artifact of where it came from, not
--- content. The decoders do not skip it: JSON and XML report a puzzling error, YAML glues it onto
--- the first key's name.

local BOM = "\239\187\191"

--- `text` without a leading byte-order mark.
---@param text string
---@return string
return function(text)
  if text:sub(1, #BOM) == BOM then
    return text:sub(#BOM + 1)
  end
  return text
end
