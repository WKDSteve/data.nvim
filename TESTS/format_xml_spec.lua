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

describe("data.format.xml attribute values typed over several lines", function()
  local source = { "<svg>", '  <path d="M 0 0', "\t\tL 1&#10;1", '     Z" e="a\tb"/>', "</svg>" }
  local text = table.concat(source, "\n")

  for _, mode in ipairs({ "pretty", "sort" }) do
    it(mode .. ": leaves them as they stand, and a second run changes nothing", function()
      local lines = xml_fmt.render(xml_fmt.decode(text), mode)
      ---@diagnostic disable-next-line: undefined-field
      assert.same(source, lines)
      local again = xml_fmt.render(xml_fmt.decode(table.concat(lines, "\n")), mode)
      ---@diagnostic disable-next-line: undefined-field
      assert.same(source, again)
    end)
  end

  it("compact: writes a space for each, a reference stays", function()
    local lines = xml_fmt.render(xml_fmt.decode(text), "compact")
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<svg><path d="M 0 0   L 1&#10;1      Z" e="a b"/></svg>' }, lines)
  end)

  it("keeps a literal CR of a value in pretty, where compact writes one space", function()
    local value = xml_fmt.decode('<a k="1\r\n2"/>')
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<a k="1\r', '2"/>' }, xml_fmt.render(value, "pretty"))
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<a k="1 2"/>' }, xml_fmt.render(value, "compact"))
  end)

  it("writes the value set since decoding, not the one of the source", function()
    local value = xml_fmt.decode('<a k="1\n2"/>')
    value.attrs.k = "3\n4"
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ '<a k="3&#10;4"/>' }, xml_fmt.render(value, "pretty"))
  end)
end)

describe("data.format.xml CR in text", function()
  it("writes a referenced one as a reference again, in every writing mode", function()
    local value = xml_fmt.decode("<a><b>1&#13;2</b><c>3&#xD;&#10;4</c></a>")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(
      { "<a>", "  <b>1&#13;2</b>", "  <c>3&#13;", "4</c>", "</a>" },
      xml_fmt.render(value, "pretty")
    )
    ---@diagnostic disable-next-line: undefined-field
    assert.same({ "<a><b>1&#13;2</b><c>3&#13;&#10;4</c></a>" }, xml_fmt.render(value, "compact"))
  end)

  it("reads a literal CR LF or CR as LF, as XML does, CDATA included", function()
    local value = xml_fmt.decode("<a><b>1\r\n2\r3</b><c><![CDATA[4\r\n5]]></c></a>")
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("1\n2\n3", value.children[1].children[1])
    ---@diagnostic disable-next-line: undefined-field
    assert.equals("4\n5", value.children[2].children[1])
  end)
end)

describe("text beside elements", function()
  local LF = string.char(10)

  it("stays as it is in pretty, sort and compact, also on a second run", function()
    for _, source in ipairs({
      "<p>Hello <b>bold</b> <i>it</i>, bye</p>",
      "<p>Hi <b><i>a</i> <u>b</u></b></p>",
    }) do
      for _, mode in ipairs({ "pretty", "sort", "compact" }) do
        local once = xml_fmt.render(xml_fmt.decode(source), mode)
        ---@diagnostic disable-next-line: undefined-field
        assert.same({ source }, once)
        ---@diagnostic disable-next-line: undefined-field
        assert.same({ source }, xml_fmt.render(xml_fmt.decode(table.concat(once, LF)), mode))
      end
    end
  end)

  it("does not stop the indentation of the elements around it", function()
    local value = xml_fmt.decode("<d><p>a <b>b</b></p><q><r/></q></d>")
    ---@diagnostic disable-next-line: undefined-field
    assert.same(
      { "<d>", "  <p>a <b>b</b></p>", "  <q>", "    <r/>", "  </q>", "</d>" },
      xml_fmt.render(value, "pretty")
    )
  end)

  it("refuses an attribute given twice instead of dropping a value", function()
    local value, err = xml_fmt.decode('<a x="1" x="2"/>')
    ---@diagnostic disable-next-line: undefined-field
    assert.is_nil(value)
    ---@diagnostic disable-next-line: undefined-field
    assert.is_truthy(tostring(err):find("duplicate attribute", 1, true))
  end)
end)
