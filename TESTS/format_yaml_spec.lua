-- Test code: when something here comes back nil -- a require, a decode, a
-- format lookup -- this file must crash and name it. The nil guards LuaLS
-- asks for below would hide the very failure this spec exists to catch.
---@diagnostic disable: need-check-nil
-- Every `disable-next-line: undefined-field` below suppresses assert.* --
-- luassert's augmentation of the global `assert` table (workspace.check-
-- ThirdParty is off, so no busted/luassert stub is injected) -- not a real gap.
-- TESTS/format_yaml_spec.lua — data.format.yaml

local yaml_fmt = require("data.format.yaml")

describe("data.format.yaml.decode", function()
  it("decodes a plain map", function()
    local value, err = yaml_fmt.decode("a: 1\nb: x\n")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(err)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals(1, value.a)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("x", value.b)
  end)

  it("reports an error instead of throwing on bad indentation", function()
    local value, err = yaml_fmt.decode("a: 1\n  b: 2\n")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(value)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.yaml.render", function()
  local value = { user = { id = 1, name = "Ana" }, level = "error" }

  it("pretty: multi-line, sorted keys, default 2-space indent", function()
    local lines = yaml_fmt.render(value, "pretty")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level: error", "user:", "  id: 1", "  name: Ana" }, lines)
  end)

  it("pretty: honors an explicit indent width", function()
    local lines = yaml_fmt.render(value, "pretty", { indent = 4 })
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level: error", "user:", "    id: 1", "    name: Ana" }, lines)
  end)

  it("sort: identical to pretty (no source key order survives decode)", function()
    local pretty_lines = yaml_fmt.render(value, "pretty")
    local sort_lines = yaml_fmt.render(value, "sort")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(pretty_lines, sort_lines)
  end)

  it("lines: one 'path: value' per leaf, nested keys dotted, sorted", function()
    local lines = yaml_fmt.render(value, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level: error", "user.id: 1", "user.name: Ana" }, lines)
  end)

  it("keys: only the dotted paths, no values", function()
    local lines = yaml_fmt.render(value, "keys")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level", "user.id", "user.name" }, lines)
  end)

  it("lines: an empty nested table leaf renders visibly, not as a blank value", function()
    -- Regression: yaml.encode({}) returns "" (correct for a top-level empty
    -- document), which display() used to pass straight through, rendering
    -- an empty nested object/array leaf indistinguishable from an actual
    -- empty-string leaf.
    local lines = yaml_fmt.render({ a = {} }, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a: {}" }, lines)
  end)

  it("compact is not supported and reports an error, not a crash", function()
    local lines, err = yaml_fmt.render(value, "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)

  it("an unknown mode is reported as an error, not a crash", function()
    local lines, err = yaml_fmt.render(value, "nonsense")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.yaml lines: numbers", function()
  it("shows a long ID with all its digits", function()
    local decoded = yaml_fmt.decode("id: 123456789012345")
    local lines = yaml_fmt.render(decoded, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 123456789012345" }, lines)
  end)

  it("writes nothing but the number beyond what a double holds exactly", function()
    local lines = yaml_fmt.render({ id = 2 ^ 53 + 2 }, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 9007199254740994" }, lines)
  end)

  it("keeps all digits of a 19-digit ID instead of an exponent", function()
    local lines = yaml_fmt.render(yaml_fmt.decode("id: -1234567890123456789"), "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: -1234567890123456789" }, lines)
  end)
end)

describe("data.format.yaml lines: written text reads back as the same value", function()
  local source = table.concat({
    "big: 1234567890123456789",
    "list:",
    "  - 9007199254740993",
    "  - id: -1234567890123456789",
    "over: 123456789012345678901234567890",
    "ratio: 1.10",
    "mask: 0x1A",
  }, "\n")

  it("shows every number as the source wrote it, with nothing behind it", function()
    local lines = yaml_fmt.render(yaml_fmt.decode(source), "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({
      "big: 1234567890123456789",
      "list.1: 9007199254740993",
      "list.2.id: -1234567890123456789",
      "mask: 0x1A",
      "over: 123456789012345678901234567890",
      "ratio: 1.10",
    }, lines)
  end)

  it("keeps numbers numbers when the written lines are read again", function()
    local decoded = yaml_fmt.decode(source)
    local lines = yaml_fmt.render(decoded, "lines")
    local again = yaml_fmt.decode(table.concat(lines, "\n"))
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("number", type(again.big))
    ---@diagnostic disable-next-line: undefined-field
    assert.equals(decoded.big, again.big)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals(decoded.over, again.over)
  end)
end)

describe("data.format.yaml to json: numbers beyond 2^53", function()
  local json_fmt = require("data.format.json")

  it("writes the source digits, not a rounded number", function()
    local decoded = yaml_fmt.decode("a: 9007199254740993\nb: +123456789012345678901234567890")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(
      { '{"a":9007199254740993,"b":123456789012345678901234567890}' },
      json_fmt.render(decoded, "compact")
    )
  end)

  it("writes a float with a bare dot as the same number", function()
    local decoded = yaml_fmt.decode("a: .5e20\nb: -5.e20\nc: +123456789012345678901.")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(
      { '{"a":0.5e20,"b":-5e20,"c":123456789012345678901}' },
      json_fmt.render(decoded, "compact")
    )
  end)

  it("refuses a spelling JSON cannot write without changing the number", function()
    local lines, err = json_fmt.render(yaml_fmt.decode("a: 0xFFFFFFFFFFFFFFFFFF"), "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.yaml find_opaque: values the decoder only keeps as text", function()
  ---@param lines string[]
  local function find(lines)
    return yaml_fmt.find_opaque(table.concat(lines, "\n"))
  end

  it("reports flow values with their line", function()
    for _, line in ipairs({
      "a: [1, 2]",
      "a: {b: 1}",
      "a: []",
      "- [1]",
      "-   {b: 1}",
      "- a: [1]",
      "- - [1]",
      '"a b": [1] # c',
      "[1, 2]",
      "  a: [1]\r",
    }) do
      assert.same({ line = 2, kind = "flow value" }, find({ "x: 1", line }), line)
    end
  end)

  it("reports tags on values, items and keys", function()
    for _, line in ipairs({ "a: !!str 1", "- !Ref name", "a: !x", "!!str a: 1", "!Ref" }) do
      assert.same({ line = 1, kind = "tag" }, find({ line }), line)
    end
  end)

  it("leaves quoted and plain strings and comments alone", function()
    assert.is_nil(find({
      'a: "[1]"',
      "b: '{a: 1}'",
      'c: "!x"',
      '- "[1]"',
      "- '!x'",
      '"[k]": 1',
      "'it''s: [no]': 2",
      'd: "a: [1]"',
      "e: a [1] {2} !3",
      "f: http://host/[1]",
      "g: 1 # [2] !x",
      "# h: [1]",
      "i: text # j: [1]",
      "k: key: [1]",
    }))
  end)

  it("leaves the text of block scalars alone", function()
    assert.is_nil(find({
      "a: |",
      "  [1]",
      "",
      "  !x: {y}",
      "  b: [1]",
      "c: >- # folded",
      "  {2}",
      "- |",
      " [3]",
      "- d: |+",
      "    !e",
    }))
  end)

  it("looks again after a block scalar ends", function()
    assert.same({ line = 3, kind = "flow value" }, find({ "a: |", "  [1]", "b: [2]" }))
    assert.same({ line = 3, kind = "tag" }, find({ "- d: |", "    text", "  e: !x" }))
  end)
end)

describe(":YAML to json with flow values or tags", function()
  ---@param lines string[]
  ---@param cmd string
  ---@return string[] after
  ---@return string messages
  ---@return integer bufnr
  local function run(lines, cmd)
    for _, name in ipairs({ "data", "data.config", "data.bindings", "data.bindings.usrcmds" }) do
      package.loaded[name] = nil
    end
    require("data").setup()
    local bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(bufnr)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    local msgs = {}
    local orig = vim.notify
    vim.notify = function(msg)
      msgs[#msgs + 1] = tostring(msg)
    end
    local ok, err = pcall(vim.cmd, cmd)
    vim.wait(30)
    vim.notify = orig
    assert(ok, err)
    return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), table.concat(msgs, "\n"), bufnr
  end

  it("does not replace the source, and names the line", function()
    for line, kind in pairs({ ["b: [1, 2]"] = "flow value", ["b: !!str 1"] = "tag" }) do
      local after, msgs = run({ "a: 1", line }, "YAML to json")
      assert.same({ "a: 1", line }, after)
      assert.matches("line 2 of the input holds a " .. kind, msgs)
    end
  end)

  it("--split writes the copy and says so", function()
    local _, msgs, bufnr = run({ "a: [1]" }, "YAML to json --split")
    assert.same({ "{", '  "a": "[1]"', "}" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    assert.same({ "a: [1]" }, vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
    assert.matches("is a plain string in the result", msgs)
  end)

  it("--out-reg onto the source register is refused", function()
    vim.fn.setreg("a", "a: {b: 1}")
    local _, msgs = run({ "" }, "YAML to json --reg=a --out-reg=a")
    assert.equals("a: {b: 1}", vim.fn.getreg("a"))
    assert.matches("holds a flow value", msgs)
  end)

  it("converts a quoted string that only looks like one", function()
    local after, msgs = run({ 'a: "[1]"' }, "YAML to json")
    assert.same({ "{", '  "a": "[1]"', "}" }, after)
    assert.is_nil(msgs:find("holds a", 1, true))
  end)

  it("to yaml from JSON is not affected", function()
    local after = run({ '{"a": "[1]"}' }, "JSON to yaml")
    assert.equals(1, #after)
  end)
end)

describe("data.format.yaml lines/keys: control characters in a key", function()
  it("a quoted key with an escaped newline stays one line", function()
    local decoded = yaml_fmt.decode('"a\\nb": 1')
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a\\nb" }, yaml_fmt.render(decoded, "keys"))
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a\\nb: 1" }, yaml_fmt.render(decoded, "lines"))
  end)
end)
