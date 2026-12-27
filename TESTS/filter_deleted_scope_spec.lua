-- TESTS/filter_deleted_scope_spec.lua — lines of the scope deleted while `filter` waits for its
-- clauses or its preview answer do not come back with the result.

---@return string[] result # the buffer
---@return string msgs
local function filter_while(flags, during_filter, during_preview)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "before", '{"a":1}', "after" })
  local had_filter, had_preview = package.loaded["data.filter"], package.loaded["data.preview"]
  package.loaded["data.filter"] = {
    run = function(_, _, _, on_done)
      if during_filter then
        during_filter(bufnr)
      end
      on_done({ "a: 1" }, nil)
    end,
  }
  package.loaded["data.preview"] = {
    confirm = function(_, on_decision)
      if during_preview then
        during_preview(bufnr)
      end
      on_decision(true)
    end,
  }
  local msgs = {}
  local orig = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg)
    msgs[#msgs + 1] = tostring(msg)
  end
  require("data").filter("json", { range = 2, line1 = 2, line2 = 2 }, {}, flags)
  vim.wait(30)
  vim.notify = orig
  package.loaded["data.filter"], package.loaded["data.preview"] = had_filter, had_preview
  local result = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  return result, table.concat(msgs, "\n")
end

local function delete_scope(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, {})
end

describe("filter after the scope was deleted", function()
  before_each(function()
    require("data").setup()
  end)

  it("discards the result when deleted during the prompt", function()
    local out, msgs = filter_while({}, delete_scope)
    assert.same({ "before", "after" }, out)
    assert.is_true(msgs:find("scope was deleted", 1, true) ~= nil, msgs)
  end)

  it("discards the result when deleted during the preview", function()
    local out, msgs = filter_while({ preview = true }, nil, delete_scope)
    assert.same({ "before", "after" }, out)
    assert.is_true(msgs:find("scope was deleted", 1, true) ~= nil, msgs)
  end)

  it("still writes when lines around the scope were deleted", function()
    local out = filter_while({}, function(bufnr)
      vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, {})
    end)
    assert.same({ "a: 1", "after" }, out)
  end)
end)
