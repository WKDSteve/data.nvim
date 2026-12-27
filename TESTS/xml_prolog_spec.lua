-- TESTS/xml_prolog_spec.lua — a rewrite of XML keeps what stands in front of the root element and
-- never drops a comment from the input without saying so.

---@param lines string[]
---@param mode string
---@param flags? table
---@return string[] result # the buffer
---@return string msgs
local function rewrite(lines, mode, flags)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local msgs = {}
  local orig = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg)
    msgs[#msgs + 1] = tostring(msg)
  end
  require("data").run("xml", mode, { range = 0, line1 = 1, line2 = 1 }, {}, flags)
  vim.wait(30)
  vim.notify = orig
  local result = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  return result, table.concat(msgs, "\n")
end

local DECL = '<?xml version="1.0" encoding="ISO-8859-1"?>'
local DOCTYPE = '<!DOCTYPE a [<!ENTITY x "hi">]>'

describe("XML rewrite", function()
  before_each(function()
    require("data").setup()
  end)

  it("pretty keeps declaration, comment and DOCTYPE in front of the root", function()
    local out = rewrite({ DECL, "<!-- head -->", DOCTYPE, "<a><b>1</b></a>" }, "pretty")
    assert.same({ DECL, "<!-- head -->", DOCTYPE, "<a>", "  <b>1</b>", "</a>" }, out)
  end)

  it("compact keeps them too", function()
    assert.same({ DECL, "<a><b/></a>" }, (rewrite({ DECL, "<a>", "  <b/>", "</a>" }, "compact")))
  end)

  for _, mode in ipairs({ "pretty", "sort", "compact" }) do
    it(mode .. " refuses to replace an input with a comment inside the root", function()
      local input = { "<a><!-- keep me --><b/></a>" }
      local out, msgs = rewrite(input, mode)
      assert.same(input, out)
      assert.is_true(msgs:find("has comments", 1, true) ~= nil, msgs)
    end)
  end

  it("refuses for a comment behind the root", function()
    local input = { "<a/>", "<!-- tail -->" }
    assert.same(input, (rewrite(input, "pretty")))
  end)

  it("writes a copy without the comment to a register and says so", function()
    local _, msgs = rewrite({ "<a><!-- c --><b/></a>" }, "compact", { out_reg = "q" })
    assert.equals("<a><b/></a>\n", vim.fn.getreg("q"))
    assert.is_true(msgs:find("not carried over", 1, true) ~= nil, msgs)
  end)

  it("takes <!-- inside CDATA for text", function()
    local out = rewrite({ "<a><![CDATA[<!-- no comment -->]]></a>" }, "compact")
    assert.same({ "<a>&lt;!-- no comment --&gt;</a>" }, out)
  end)
end)
