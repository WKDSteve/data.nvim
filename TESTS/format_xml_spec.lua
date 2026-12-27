-- Test code: when something here comes back nil -- a require, a decode, a
-- format lookup -- this file must crash and name it. The nil guards LuaLS
-- asks for below would hide the very failure this spec exists to catch.
---@diagnostic disable: need-check-nil
-- Every `disable-next-line: undefined-field` below suppresses assert.* --
-- luassert's augmentation of the global `assert` table (workspace.check-
-- ThirdParty is off, so no busted/luassert stub is injected) -- not a real gap.
-- TESTS/format_xml_spec.lua — data.format.xml

local xml_fmt = require("data.format.xml")

describe("data.format.xml.decode", function()
  it("decodes a simple element tree", function()
    local value, err = xml_fmt.decode('<user id="1"><name>Ana</name></user>')
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(err)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("user", value.tag)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("1", value.attrs.id)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("Ana", value.children[1].children[1])
  end)

  it("reports an error instead of throwing on malformed input", function()
    local value, err = xml_fmt.decode("<a><b></c></a>")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(value)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.xml.render", function()
  local value = {
    tag = "user",
    attrs = { id = "1" },
    children = { { tag = "name", attrs = {}, children = { "Ana" } } },
  }

  it("pretty: multi-line, default 2-space indent", function()
    local lines = xml_fmt.render(value, "pretty")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<user id="1">', "  <name>Ana</name>", "</user>" }, lines)
  end)

  it("pretty: honors an explicit indent width", function()
    local lines = xml_fmt.render(value, "pretty", { indent = 4 })
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<user id="1">', "    <name>Ana</name>", "</user>" }, lines)
  end)

  it("compact: exactly one line", function()
    local lines = xml_fmt.render(value, "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<user id="1"><name>Ana</name></user>' }, lines)
  end)

  it(
    "sort: identical to pretty (attributes are always sorted; element order never changes)",
    function()
      local pretty_lines = xml_fmt.render(value, "pretty")
      local sort_lines = xml_fmt.render(value, "sort")
      ---@diagnostic disable-next-line: undefined-field
      assert.same(pretty_lines, sort_lines)
    end
  )

  it("lines: flattens the raw element tree, not a JSON-like objectification", function()
    local lines = xml_fmt.render(value, "lines")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({
      "attrs.id: 1",
      "children.1.attrs: {}",
      "children.1.children.1: Ana",
      "children.1.tag: name",
      "tag: user",
    }, lines)
  end)

  it("keys: only the dotted paths, no values", function()
    local lines = xml_fmt.render(value, "keys")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({
      "attrs.id",
      "children.1.attrs",
      "children.1.children.1",
      "children.1.tag",
      "tag",
    }, lines)
  end)

  it("an unknown mode is reported as an error, not a crash", function()
    local lines, err = xml_fmt.render(value, "nonsense")
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(lines)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_not_nil(err)
  end)
end)

describe("data.format.xml compact: line breaks in text and attributes", function()
  it(
    "writes them as character references, so the result is one line with the same content",
    function()
      local decoded = xml_fmt.decode('<a k="x&#10;y"><b>one\ntwo</b></a>')
      local lines = xml_fmt.render(decoded, "compact")
      ---@diagnostic disable-next-line: undefined-field
      assert.same({ '<a k="x&#10;y"><b>one&#10;two</b></a>' }, lines)
      ---@diagnostic disable-next-line: undefined-field
      assert.same(decoded, xml_fmt.decode(lines[1]))
    end
  )
end)

describe("data.format.xml attribute values: tabs and line breaks", function()
  local referenced = '<a k="1&#10;2&#13;3&#x9;4"><b k="&#xA;">t</b><c/></a>'

  it("reads a literal one as a space, a CR LF pair as one", function()
    local value = xml_fmt.decode('<a k="1\n2\r\n3\r4\t5" l=\'>\n"\'><b k="x\ny"/></a>')
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("1 2 3 4 5", value.attrs.k)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('> "', value.attrs.l)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("x y", value.children[1].attrs.k)
  end)

  it("leaves text, CDATA and comments as they are", function()
    local value = xml_fmt.decode(
      '<!-- k="\n" --><a><!-- <a k="\n"> --><b>say "\n"</b><c><![CDATA[<a k="\t">]]></c></a>'
    )
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('say "\n"', value.children[1].children[1])
    ---@diagnostic disable-next-line: undefined-field
    assert.equals('<a k="\t">', value.children[2].children[1])
  end)

  it("keeps a referenced one as written by the source", function()
    local value = xml_fmt.decode(referenced)
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("1\n2\r3\t4", value.attrs.k)
  end)

  for _, mode in ipairs({ "pretty", "sort" }) do
    it(mode .. ": writes it as a reference, and a second run changes nothing", function()
      local lines = xml_fmt.render(xml_fmt.decode(referenced), mode)
      ---@diagnostic disable-next-line: undefined-field
      assert.same({ '<a k="1&#10;2&#13;3&#9;4">', '  <b k="&#10;">t</b>', "  <c/>", "</a>" }, lines)
      local again = xml_fmt.render(xml_fmt.decode(table.concat(lines, "\n")), mode)
      ---@diagnostic disable-next-line: undefined-field
      assert.same(lines, again)
    end)
  end

  it("compact: writes a tab and a CR as references too", function()
    local lines = xml_fmt.render(xml_fmt.decode(referenced), "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<a k="1&#10;2&#13;3&#9;4"><b k="&#10;">t</b><c/></a>' }, lines)
  end)
end)
