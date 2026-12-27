-- TESTS/yaml_json_leading_zero_spec.lua — `:YAML to json` keeps a number with a leading zero as
-- the text it was; `00123` must not arrive as 123.

---@param lines string[]
---@return string # the JSON, without blanks
local function to_json(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  require("data").convert("yaml", "json", { range = 0, line1 = 1, line2 = 1 })
  local out = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "")
  vim.api.nvim_buf_delete(bufnr, { force = true })
  return (out:gsub("%s", ""))
end

describe("YAML -> JSON with a leading zero", function()
  before_each(function()
    require("data").setup()
  end)

  it("keeps it as text, behind a key, in a list and nested", function()
    assert.equals(
      '{"a":"00123","b":{"c":["-007","0012.5"]}}',
      to_json({ "a: 00123", "b:", "  c:", "    - -007", "    - 0012.5" })
    )
  end)

  it("leaves numbers that only start with one zero alone", function()
    assert.equals('{"a":0,"b":0.5,"c":123}', to_json({ "a: 0", "b: 0.5", "c: 123" }))
  end)
end)
