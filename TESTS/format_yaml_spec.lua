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
