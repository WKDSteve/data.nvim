-- TESTS/xml_entities_spec.lua — a rewrite never turns an entity reference it cannot resolve into
-- literal text.

---@param lines string[]
---@param flags? table
---@return string[] result # the buffer
---@return string msgs
local function pretty(lines, flags)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local msgs = {}
  local orig = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg)
    msgs[#msgs + 1] = tostring(msg)
  end
  require("data").run("xml", "pretty", { range = 0, line1 = 1, line2 = 1 }, {}, flags)
  vim.wait(30)
  vim.notify = orig
  local result = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  return result, table.concat(msgs, "\n")
end

describe("XML entity references", function()
  before_each(function()
    require("data").setup()
  end)

  it("refuses a named entity it does not know, and names the line", function()
    local input = { "<a>", "  <b>x&nbsp;y</b>", "</a>" }
    local out, msgs = pretty(input)
    assert.same(input, out)
    assert.is_true(msgs:find("line 2: &nbsp;", 1, true) ~= nil, msgs)
  end)

  it("refuses one a DOCTYPE defines, in an attribute too", function()
    local input = { '<!DOCTYPE a [<!ENTITY x "hi">]>', '<a v="&x;"/>' }
    assert.same(input, (pretty(input)))
  end)

  it("writes a copy to a register and warns", function()
    local _, msgs = pretty({ "<a>&nbsp;</a>" }, { out_reg = "q" })
    assert.equals("<a>&amp;nbsp;</a>\n", vim.fn.getreg("q"))
    assert.is_true(msgs:find("cannot be resolved", 1, true) ~= nil, msgs)
  end)

  it("takes the predefined, numeric and CDATA ones", function()
    local out, msgs = pretty({ '<a v="&amp;&#65;&#x42;"><![CDATA[&nbsp;]]></a>' })
    assert.same({ '<a v="&amp;AB">&amp;nbsp;</a>' }, out)
    assert.equals("", msgs)
  end)
end)
