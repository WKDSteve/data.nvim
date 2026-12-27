-- TESTS/json_yaml_empties_spec.lua — `:JSON to yaml` keeps empty objects and arrays; written as
-- nothing they would read back as null.

---@param json string
---@return string[]
local function to_yaml(json)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { json })
  require("data").convert("json", "yaml", { range = 0, line1 = 1, line2 = 1 })
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  return lines
end

describe("JSON -> YAML with empty containers", function()
  before_each(function()
    require("data").setup()
  end)

  it("writes {} and [] behind a key", function()
    assert.same({ "a: {}", "b: []" }, to_yaml('{"a":{},"b":[]}'))
  end)

  it("writes them as list items", function()
    assert.same({ "- {}", "- []", "- 1" }, to_yaml("[{},[],1]"))
  end)

  it("writes them when nested, next to null and numbers", function()
    assert.same(
      { "a:", "  b:", "    - []", "c: null", "d: 1.10" },
      to_yaml('{"a":{"b":[[]]},"c":null,"d":1.10}')
    )
  end)
end)
