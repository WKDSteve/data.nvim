-- Test code: when something here comes back nil, this file must crash and name it.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- TESTS/lib_yaml_spec.lua -- what data.nvim does with what `lib.lua.yaml` notes on the metatables
-- of a decoded document (source spellings, comments). It runs with an older lib.nvim too: the
-- metatables and the "had comments" answer are supplied here, except in the last block, which
-- needs the real decoder and says so when it is not there.

local yaml_fmt = require("data.format.yaml")

---@param fn fun()
---@return string
local function notified(fn)
  local msgs = {}
  local orig = vim.notify
  vim.notify = function(msg)
    msgs[#msgs + 1] = tostring(msg)
  end
  local ok, err = pcall(fn)
  vim.wait(30)
  vim.notify = orig
  assert(ok, err)
  return table.concat(msgs, "\n")
end

---@param lines string[]
---@return integer
local function fresh(lines)
  for _, name in ipairs({ "data", "data.config", "data.bindings", "data.bindings.usrcmds" }) do
    package.loaded[name] = nil
  end
  require("data").setup()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  return bufnr
end

---@param bufnr integer
---@return string[]
local function text(bufnr)
  return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
end

describe("data.filter.tree keeps what the encoder reads from the metatables", function()
  local tree = require("data.filter.tree")

  it("a map keeps its spellings and the root keeps the comment note", function()
    local meta = { __yaml_comments = true, __yaml_keys = { a = "'a'" } }
    local out = tree.prune(setmetatable({ a = 1, b = 2 }, meta), { [1] = true })
    assert.same({ a = 1 }, out)
    assert.same(meta.__yaml_keys, getmetatable(out).__yaml_keys)
    assert.is_true(yaml_fmt.has_comments(out))
  end)

  it("a compacted list moves each item's spelling with the item", function()
    local first, third = { value = 1.1, text = "1.10" }, { value = 3.3, text = "3.30" }
    local list = setmetatable({ 1.1, 2.2, 3.3 }, { __yaml_raw = { [1] = first, [3] = third } })
    local out = tree.prune({ v = list }, { [3] = true })
    assert.same({ 3.3 }, out.v)
    assert.same({ third }, getmetatable(out.v).__yaml_raw)
    -- the original is untouched
    assert.equals(first, getmetatable(list).__yaml_raw[1])
  end)
end)

describe("a commented YAML document (answer supplied)", function()
  local real, seen
  local render

  before_each(function()
    real, render = yaml_fmt.has_comments, yaml_fmt.render
    yaml_fmt.has_comments = function()
      return true
    end
    seen = nil
    yaml_fmt.render = function(value, mode, opts)
      seen = opts and opts.drop_comments
      return render(value, mode, opts)
    end
  end)

  after_each(function()
    yaml_fmt.has_comments, yaml_fmt.render = real, render
  end)

  for _, cmd in ipairs({ "YAML pretty", "YAML sort", "YAML filter --tree" }) do
    it((":%s does not replace the source"):format(cmd), function()
      local bufnr = fresh({ "b: 2", "a: 1" })
      local msgs = notified(function()
        vim.cmd(cmd)
      end)
      assert.same({ "b: 2", "a: 1" }, text(bufnr))
      assert.matches("has comments", msgs)
    end)
  end

  it("--split gets a copy without them, and is told so", function()
    local bufnr = fresh({ "b: 2", "a: 1" })
    local msgs = notified(function()
      vim.cmd("YAML pretty --split")
    end)
    assert.is_true(seen)
    assert.matches("not carried over", msgs)
    assert.same({ "a: 1", "b: 2" }, text(vim.api.nvim_get_current_buf()))
    assert.same({ "b: 2", "a: 1" }, text(bufnr))
  end)

  it("--out-reg onto the source register is refused", function()
    fresh({ "" })
    vim.fn.setreg("a", "b: 2\na: 1")
    local msgs = notified(function()
      vim.cmd("YAML pretty --reg=a --out-reg=a")
    end)
    assert.equals("b: 2\na: 1", vim.fn.getreg("a"))
    assert.matches("has comments", msgs)
  end)

  it(":YAML to json converts and says the comments are gone", function()
    local bufnr = fresh({ "a: 1" })
    local msgs = notified(function()
      vim.cmd("YAML to json")
    end)
    assert.same({ "{", '  "a": 1', "}" }, text(bufnr))
    assert.matches("comments are not carried over", msgs)
  end)
end)

describe(":JSON ndjson with a line that decodes but cannot be written back", function()
  it("does not call it a decode failure", function()
    local bufnr = fresh({ "NaN" })
    local msgs = notified(function()
      vim.cmd("JSON ndjson")
    end)
    assert.same({ "NaN" }, text(bufnr))
    assert.matches("could not be written back", msgs)
    assert.is_nil(msgs:find("could not be decoded", 1, true))
  end)
end)

describe("the real decoder of a lib.nvim that notes comments and spellings", function()
  local probe = require("lib.lua.yaml").simple_parse("# c\na: 1")
  if not yaml_fmt.has_comments(probe) then
    it("n/a with this lib.nvim", function()
      print("n/a  lib.nvim does not note YAML comments or spellings")
    end)
    return
  end

  it(":YAML pretty leaves a commented document alone", function()
    local bufnr = fresh({ "# why", "a: 1" })
    local msgs = notified(function()
      vim.cmd("YAML pretty")
    end)
    assert.same({ "# why", "a: 1" }, text(bufnr))
    assert.matches("has comments", msgs)
  end)

  it("a pruned tree is written with the source spellings", function()
    local value = yaml_fmt.decode("v:\n  - 1.0\n  - 1.10\nw: ~")
    local pruned = require("data.filter.tree").prune(value, { [2] = true, [3] = true })
    assert.same({ "v:", "  - 1.10", "w: ~" }, yaml_fmt.render(pruned, "pretty"))
  end)
end)

describe("a pruned list keeps every spelling of the source", function()
  local probe = require("lib.lua.yaml").simple_parse("a: 1.10")
  if not (getmetatable(probe) or {}).__yaml_raw then
    it("n/a with this lib.nvim", function()
      print("n/a  lib.nvim does not note YAML spellings")
    end)
    return
  end

  local BOM = string.char(239, 187, 191)
  -- The two `drop` items go: one before the kept ones and one after, so every kept item moves.
  local source = {
    "---",
    "items:",
    "  - drop",
    "  - !ref two",
    "  - 'three'",
    '  - "four"',
    "  - [5, 6]",
    "  - {k: v}",
    "  - 1.10",
    "  - drop",
    "single: 'a'",
    "version: 1.10",
  }
  local want = vim.tbl_filter(function(line)
    return line ~= "  - drop"
  end, source)

  it("tag, quotes, flow values, 1.10, --- and the BOM survive prune", function()
    local value = assert(yaml_fmt.decode(BOM .. table.concat(source, "\n")))
    local items = assert(require("lib.lua.tables").path_flatten(value))
    local keep = {}
    for i, item in ipairs(items) do
      keep[i] = item.value ~= "drop" or nil
    end
    local pruned = require("data.filter.tree").prune(value, keep)

    local expected = vim.deepcopy(want)
    expected[1] = BOM .. expected[1]
    assert.same(expected, yaml_fmt.render(pruned, "pretty"))
  end)

  -- Without the BOM: the commands strip it before they decode (see `malformed_spec`).
  it(":YAML filter --tree writes them back as the source had them", function()
    local bufnr = fresh(source)
    local orig_select, orig_input = vim.ui.select, vim.ui.input
    local rounds = 0
    -- one "line excludes drop" clause, then dismiss the next round to commit
    vim.ui.select = function(choices, _, cb)
      rounds = rounds + 1
      for _, c in ipairs(choices) do
        if rounds == 1 and c.kind == "add" and c.field == "line" and c.negate then
          return cb(c)
        end
      end
      cb(nil)
    end
    vim.ui.input = function(_, cb)
      cb("drop")
    end

    local ok, msgs = pcall(notified, function()
      vim.cmd("YAML filter --tree")
    end)
    vim.ui.select, vim.ui.input = orig_select, orig_input

    assert(ok, msgs)
    assert.equals("", msgs)
    assert.same(want, text(bufnr))
  end)
end)
