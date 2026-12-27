-- Test code: when something here comes back nil -- a require, a decode, a
-- format lookup -- this file must crash and name it. The nil guards LuaLS
-- asks for below would hide the very failure this spec exists to catch.
---@diagnostic disable: need-check-nil
-- Every `disable-next-line: undefined-field` below suppresses assert.* --
-- luassert's augmentation of the global `assert` table (workspace.check-
-- ThirdParty is off, so no busted/luassert stub is injected) -- not a real gap.
-- TESTS/format_json_spec.lua — data.format.json

local json_fmt = require("data.format.json")

describe("data.format.json.decode", function()
  it("decodes a plain object", function()
    local value, err = json_fmt.decode('{"a":1,"b":"x"}')
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(err)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals(1, value.a)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("x", value.b)
  end)

  it("reports an error instead of throwing on malformed input", function()
    local value, err = json_fmt.decode("{not json")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(value)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.json.render", function()
  local value = { user = { id = 1, name = "Ana" }, level = "error" }

  it("pretty: multi-line, sorted keys, default 2-space indent", function()
    local lines = json_fmt.render(value, "pretty")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_true(#lines > 1, "pretty output spans multiple lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('  "level": "error",', lines[2])
  end)

  it("pretty: honors an explicit indent width", function()
    local lines = json_fmt.render(value, "pretty", { indent = 4 })
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('    "level": "error",', lines[2])
  end)

  it("compact: exactly one line", function()
    local lines = json_fmt.render(value, "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.equals(1, #lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('{"level":"error","user":{"id":1,"name":"Ana"}}', lines[1])
  end)

  it("sort: identical to pretty (no source key order survives decode)", function()
    local pretty_lines = json_fmt.render(value, "pretty")
    local sort_lines = json_fmt.render(value, "sort")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(pretty_lines, sort_lines)
  end)

  it("lines: one 'path: value' per leaf, nested keys dotted, sorted", function()
    local lines = json_fmt.render(value, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level: error", "user.id: 1", "user.name: Ana" }, lines)
  end)

  it("lines: a custom separator is threaded through path_flatten", function()
    local lines = json_fmt.render(value, "lines", { sep = "/" })
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level: error", "user/id: 1", "user/name: Ana" }, lines)
  end)

  it("keys: only the dotted paths, no values", function()
    local lines = json_fmt.render(value, "keys")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "level", "user.id", "user.name" }, lines)
  end)

  it("null: vim.json.decode's NULL sentinel displays as the literal 'null'", function()
    local decoded = json_fmt.decode('{"a":null}')
    local lines = json_fmt.render(decoded, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a: null" }, lines)
  end)

  it("an unknown mode is reported as an error, not a crash", function()
    local lines, err = json_fmt.render(value, "nonsense")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.json lines: numbers", function()
  it("shows a long ID with all its digits, as compact does", function()
    local decoded = json_fmt.decode('{"id":123456789012345,"ratio":0.1}')
    local lines = json_fmt.render(decoded, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 123456789012345", "ratio: 0.1" }, lines)
  end)

  it("writes nothing but the number beyond what a double holds exactly", function()
    local lines = json_fmt.render({ id = 2 ^ 53 + 2 }, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 9007199254740994" }, lines)
  end)

  it("keeps the source digits of a 19-digit ID", function()
    local lines = json_fmt.render(json_fmt.decode('{"id":1234567890123456789}'), "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 1234567890123456789" }, lines)
  end)
end)

describe("data.format.json: numbers beyond 2^53", function()
  local source = table.concat({
    '{"big":1234567890123456789,"exp":1e400,"list":[9223372036854775808,18446744073709551615,',
    '-99999999999999999999999,9007199254740993,1],"text":"id 18446744073709551615 \\" [2"}',
  })

  local function render(mode)
    local decoded, err = json_fmt.decode(source)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(err)
    local lines, rerr = json_fmt.render(decoded, mode)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(rerr)
    return lines
  end

  it("shows the source digits in lines, not a rounded or clamped number", function()
    ---@diagnostic disable-next-line: undefined-field
    assert.same({
      "big: 1234567890123456789",
      "exp: 1e400",
      "list.1: 9223372036854775808",
      "list.2: 18446744073709551615",
      "list.3: -99999999999999999999999",
      "list.4: 9007199254740993",
      "list.5: 1",
      'text: id 18446744073709551615 " [2',
    }, render("lines"))
  end)

  it("writes the source digits back as numbers", function()
    ---@diagnostic disable-next-line: undefined-field
    assert.same({
      '{"big":1234567890123456789,"exp":1e400,"list":[9223372036854775808,18446744073709551615,'
        .. '-99999999999999999999999,9007199254740993,1],"text":"id 18446744073709551615 \\" [2"}',
    }, render("compact"))
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('  "big": 1234567890123456789,', render("pretty")[2])
  end)

  it("keeps empty objects and arrays beside such a number", function()
    local decoded = json_fmt.decode('{"a":{},"b":[],"c":{"id":18446744073709551615}}')
    ---@diagnostic disable-next-line: undefined-field
    assert.same(
      { '{"a":{},"b":[],"c":{"id":18446744073709551615}}' },
      json_fmt.render(decoded, "compact")
    )
  end)

  it("refuses a document that is only such a number", function()
    local decoded, err = json_fmt.decode("18446744073709551615")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(decoded)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)

  it("converts to YAML with the same digits", function()
    local yaml_fmt = require("data.format.yaml")
    local decoded = json_fmt.decode('{"id":18446744073709551615}')
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "id: 18446744073709551615" }, yaml_fmt.render(decoded, "pretty"))
  end)
end)

describe("data.format.json: big numbers through filter --tree", function()
  it("keeps the digits of an item that moved up in its array", function()
    local decoded = json_fmt.decode("[1,18446744073709551615]")
    local pruned = require("data.filter.tree").prune(decoded, { [2] = true })
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "[18446744073709551615]" }, json_fmt.render(pruned, "compact"))
  end)
end)

describe("data.format.json lines/keys: control characters in a key", function()
  local value = { ["a\nb"] = { ["c\td"] = 1 } }

  it("keys: the path stays one line", function()
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a\\nb.c\\td" }, json_fmt.render(value, "keys"))
  end)

  it("lines: the path stays one line and the separator is kept as given", function()
    local tabbed = { ["a\nb"] = { ["c\rd"] = 1 } }
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "a\\nb\tc\\rd: 1" }, json_fmt.render(tabbed, "lines", { sep = "\t" }))
  end)
end)
