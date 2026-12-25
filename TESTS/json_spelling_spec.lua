-- TESTS/json_spelling_spec.lua -- a JSON number that is not touched keeps the spelling of its source
-- (`data.util.json_numbers`), in every command that writes the document back. What the decoder reads
-- with a loss is not written back at all.
--
-- A nil in here (a decode, a lookup) has to crash and name the line: no nil guards.
---@diagnostic disable: need-check-nil

local json_fmt = require("data.format.json")
local yaml_fmt = require("data.format.yaml")

-- Numbers the encoder would write otherwise.
local SPELLINGS = {
  "1.10",
  "1.0",
  "-1.500",
  "0.0",
  "-0",
  "-0.0",
  "1e3",
  "1E3",
  "1e+3",
  "1.5E-7",
  "0e0",
  "0.12345678901234567890",
  "1e-400",
  "-1e-400",
  "100000000000000.5000",
  "12345678901234567890",
  "1e400",
  "9007199254740993",
}

local function decoded(text)
  local value, err = json_fmt.decode(text)
  assert.is_nil(err)
  return value
end

---@param cmd string
---@param lines string[]
---@param clause? { [1]: string, [2]: string, [3]: boolean } # field, term, negated: the one clause of a filter
---@return string[] result # the buffer that is current afterwards
---@return string msgs
---@return integer bufnr # the buffer the command ran in
local function run(cmd, lines, clause)
  for _, name in ipairs({ "data", "data.config", "data.bindings", "data.bindings.usrcmds" }) do
    package.loaded[name] = nil
  end
  require("data").setup()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)

  local msgs, rounds = {}, 0
  local notify, select, input = vim.notify, vim.ui.select, vim.ui.input
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg)
    msgs[#msgs + 1] = tostring(msg)
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(choices, _, cb)
    rounds = rounds + 1
    for _, c in ipairs(choices) do
      if rounds == 1 and c.kind == "add" and c.field == clause[1] and c.negate == clause[3] then
        return cb(c)
      end
    end
    cb(nil)
  end
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.input = function(_, cb)
    cb(clause[2])
  end
  local ok, err = pcall(vim.cmd, cmd)
  vim.wait(30)
  vim.notify, vim.ui.select, vim.ui.input = notify, select, input
  assert(ok, err)
  return vim.api.nvim_buf_get_lines(0, 0, -1, false), table.concat(msgs, "\n"), bufnr
end

local EVERYTHING = { "path", "no such path", true }

describe("data.format.json: the spelling of a number", function()
  after_each(function()
    vim.cmd("silent! %bwipeout!")
  end)

  it("is kept in an object, in an array and as the whole document", function()
    for _, n in ipairs(SPELLINGS) do
      local object, array = ('{"k":%s}'):format(n), ("[1,%s,[%s]]"):format(n, n)
      assert.same({ object }, json_fmt.render(decoded(object), "compact"), n)
      assert.same({ array }, json_fmt.render(decoded(array), "compact"), n)
      assert.same({ "{", ('  "k": %s'):format(n), "}" }, json_fmt.render(decoded(object), "sort"))
    end
  end)

  it("does not change the decoded value", function()
    for _, n in ipairs(SPELLINGS) do
      assert.equals(tonumber(n), decoded(("[%s]"):format(n))[1], n)
    end
    assert.equals(1.1, decoded("1.10"))
  end)

  it("is kept by every command that writes the document", function()
    local source = { '{"v":1.10,"list":[1.0,1e3]}' }
    local pretty = { "{", '  "list": [', "    1.0,", "    1e3", "  ],", '  "v": 1.10', "}" }
    for _, cmd in ipairs({ "JSON", "JSON pretty", "JSON sort", "JSON ndjson", "Data pretty" }) do
      local got, msgs = run(cmd == "Data pretty" and "setf json | Data pretty" or cmd, source)
      assert.same(pretty, got, cmd)
      assert.equals("", msgs)
    end
    assert.same({ '{"list":[1.0,1e3],"v":1.10}' }, (run("JSON compact", source)))
    assert.same(pretty, (run("JSON pretty --split", source)))
    assert.same(pretty, (run("JSON filter --tree", source, EVERYTHING)))
    assert.same({ "list.1: 1.0", "list.2: 1e3", "v: 1.10" }, (run("JSON lines", source)))
    assert.same(
      { "list.1: 1.0", "list.2: 1e3", "v: 1.10" },
      (run("JSON filter", source, EVERYTHING))
    )
  end)

  it("is kept in a document that is one number", function()
    for _, cmd in ipairs({ "JSON pretty", "JSON compact", "JSON ndjson", "JSON to yaml" }) do
      assert.same({ "1.10" }, (run(cmd, { "1.10" })), cmd)
    end
    assert.same({ "1.10", "2", "1e3" }, (run("JSON ndjson", { "1.10", "2", "1e3" })))
    assert.same({ ": 1.10" }, (run("JSON lines", { "1.10" })))
  end)

  it("goes with an item that moves up in its array", function()
    local got = run(
      "JSON filter --tree",
      { '{"a":[1.10,2,3.30,"drop",4.40]}' },
      { "line", "2", true }
    )
    assert.same(
      { "{", '  "a": [', "    1.10,", "    3.30,", '    "drop",', "    4.40", "  ]", "}" },
      got
    )
  end)

  it("a clause compares the value, not the spelling", function()
    local source = { '{"a":1e3,"b":1.10,"c":7}' }
    assert.same({ "a: 1e3" }, (run("JSON filter", source, { "line", "1000", false })))
    assert.same({ "b: 1.10" }, (run("JSON filter", source, { "line", "/1%.1$/", false })))
    local _, msgs = run("JSON filter", source, { "line", "1.10", false })
    assert.matches("no entries matched", msgs)
  end)

  it("a number in a string stays text, whatever stands beside it", function()
    local source = '{"a":"1.10","b":"x \\" [1.0, {\\"k\\": 1e3}] \\\\","c":1.10,"d \\"1.0":2.0}'
    local value = decoded(source)
    assert.equals("1.10", value.a)
    assert.same({ source }, json_fmt.render(value, "compact"))
  end)

  it("keeps null, empty containers and escaped keys beside it", function()
    local source = '{"a":null,"b":{},"c":[],"d":[null,1.0,{},[]],"é":1.10}'
    assert.same({ source }, json_fmt.render(decoded(source:gsub("é", "\\u00e9")), "compact"))
  end)

  it("is kept at the deepest level the decoder allows", function()
    local source = ("["):rep(60) .. '{"k":1.10}' .. ("]"):rep(60)
    assert.same({ source }, json_fmt.render(decoded(source), "compact"))
  end)

  it("is kept with CRLF, a BOM and text around the scope", function()
    local got = run("JSON compact", { "\239\187\191{\r", '"a": 1.10,\r', '"b": 1.0\r', "}\r" })
    assert.same({ '{"a":1.10,"b":1.0}' }, got)
    got = run("2,3JSON compact", { "head", '{"a":', "1.10}", "tail" })
    assert.same({ "head", '{"a":1.10}', "tail" }, got)
  end)

  it("one undo brings the source back", function()
    local source = { '{"b":1.10,', '"a":[1.0, 2]}' }
    for _, cmd in ipairs({ "JSON pretty", "JSON filter --tree" }) do
      local got, _, bufnr = run("set undolevels=1000 | " .. cmd, source, EVERYTHING)
      assert.not_same(source, got)
      vim.cmd("silent undo")
      assert.same(source, vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), cmd)
    end
  end)
end)

describe("the spelling of a number between JSON and YAML", function()
  after_each(function()
    vim.cmd("silent! %bwipeout!")
  end)

  it("JSON to YAML keeps decimals", function()
    local got = run("JSON to yaml", { '{"a":1.10,"b":1.0,"c":-0,"d":0.12345678901234567890}' })
    assert.same({ "a: 1.10", "b: 1.0", "c: -0", "d: 0.12345678901234567890" }, got)
  end)

  it("JSON to YAML writes out an exponent, which many readers take for text", function()
    local got = run("JSON to yaml", { '{"a":1e3,"b":[1.50E1],"c":1e-400,"d":0e5,"e":1e-7}' })
    assert.same({ "a: 1000", "b:", "  - 15", "c: 1e-400", "d: 0", "e: 1e-7" }, got)
    assert.same({ "1000" }, (run("JSON to yaml", { "1e3" })))
  end)

  it("YAML to JSON keeps what JSON can write and converts the rest", function()
    local source = { "a: 1.10", "b: 1.0", "c: 1e3", "d: 0x1F", "e: +5", "f: .50", "g: 010" }
    assert.same(
      { '{"a":1.10,"b":1.0,"c":1e3,"d":31,"e":5,"f":0.50,"g":10}' },
      json_fmt.render(yaml_fmt.decode(table.concat(source, "\n")), "compact")
    )
  end)
end)

-- Every action that replaces its scope by default.
local IN_PLACE = {
  "JSON",
  "JSON pretty",
  "JSON compact",
  "JSON sort",
  "JSON lines",
  "JSON keys",
  "JSON to yaml",
  "JSON filter",
  "JSON filter --tree",
  "JSON filter --preview",
  "setf json | Data sort",
}

--- `source` is refused by every in-place action, with `pattern` in the message, and stays as it is.
local function assert_refused(source, pattern)
  for _, cmd in ipairs(IN_PLACE) do
    local got, msgs, bufnr = run(cmd, source, EVERYTHING)
    assert.equals(bufnr, vim.api.nvim_get_current_buf())
    assert.same(source, got, cmd)
    assert.matches(pattern, msgs, cmd)
    assert.matches("nothing written", msgs, cmd)
  end
end

describe("a JSON key that comes twice", function()
  after_each(function()
    vim.cmd("silent! %bwipeout!")
  end)

  it("is not written back; the message names both lines and the path", function()
    assert_refused(
      { '{"a": 1,', '"b": [0, {"c": 1,', "", '"c": {}}]}' },
      'line 4: duplicate key "b%.2%.c" %(first on line 2%)'
    )
  end)

  it("is found behind an escape and behind a value with brackets", function()
    assert_refused(
      { '{"a":"}{",', '"\\u0061":2}' },
      'line 2: duplicate key "a" %(first on line 1%)'
    )
    assert_refused({ '{"x\\"":[1,{"a":1}],"y":"\\\\","x\\u0022":2}' }, 'duplicate key "x"" ')
    assert_refused({ '{"":1,"":1}' }, 'duplicate key ""')
  end)

  it("the first of several is named", function()
    assert_refused({ '{"a":1,', '"a":2,', '"b":1,"b":1,"a":3}' }, 'line 2: duplicate key "a"')
  end)

  it("the same key in different objects is no duplicate", function()
    local source = '{"a":{"a":{"a":1},"b":"a"},"b":[{"a":1},{"a":1}],"c":"a","d":{"a":1}}'
    local got, msgs = run("JSON compact", { source })
    assert.same({ source }, got)
    assert.equals("", msgs)
    assert.equals("", (select(2, run("JSON ndjson", { source }))))
    assert.same({ '{"A":1,"a":2,"a ":3}' }, (run("JSON compact", { '{"A":1,"a":2,"a ":3}' })))
  end)

  it("in a range, the line is the one of the file", function()
    local source = { "text", "", '{"a":1,', '"a":2}', "text" }
    local got, msgs = run("3,4JSON pretty", source)
    assert.same(source, got)
    assert.matches('line 4: duplicate key "a" %(first on line 3%)', msgs)
  end)

  it("a copy is made, with a warning", function()
    local source = { '{"a":1,', '"a":2}' }
    for cmd, want in pairs({
      ["JSON compact --split"] = { '{"a":2}' },
      ["JSON lines --split"] = { "a: 2" },
      ["JSON filter --tree --split"] = { "{", '  "a": 2', "}" },
    }) do
      local got, msgs, bufnr = run(cmd, source, EVERYTHING)
      assert.same(want, got, cmd)
      assert.matches('line 2: duplicate key "a"', msgs)
      assert.is_nil(msgs:find("nothing written", 1, true))
      assert.same(source, vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
    end
    local got, msgs = run("JSON infer", source)
    assert.equals("{", got[1])
    assert.matches("duplicate key", msgs)
  end)

  it("a register is not overwritten either", function()
    vim.fn.setreg("a", { "[", '{"k":1,"k":2}]' })
    local _, msgs = run("JSON compact --reg=a --out-reg=a", { "text" })
    assert.matches("register 'a', line 2: duplicate key \"1%.k\"", msgs)
    assert.same({ "[", '{"k":1,"k":2}]' }, vim.fn.getreg("a", 1, true))
    _, msgs = run("JSON compact --reg=a --out-reg=b", { "text" })
    assert.is_nil(msgs:find("nothing written", 1, true))
    assert.same({ '[{"k":2}]' }, vim.fn.getreg("b", 1, true))
  end)

  it("ndjson leaves such a line as it is and names it", function()
    local got, msgs = run("2,5JSON ndjson", { "text", '{"a":1.0}', "", '{"a":1,"a":2}', "[2]" })
    assert.same({ "text", "{", '  "a": 1.0', "}", "", '{"a":1,"a":2}', "[", "  2", "]" }, got)
    assert.matches("1 line%(s%) left unchanged", msgs)
    assert.matches('line 4: duplicate key "a"', msgs)
  end)

  it("a number too big for a double leaves nothing behind, nor does any other value", function()
    -- { every value of the key, as written }, the last of them as it is expected
    local BIG, HUGE = "99999999999999999999", "-1e400"
    for _, case in ipairs({
      { BIG, "2" },
      { "2", BIG },
      { BIG, "1.50" },
      { "1.50", BIG },
      { BIG, "1.5" },
      { BIG, "-0" },
      { BIG, HUGE },
      { HUGE, BIG },
      { BIG, "88888888888888888888" },
      { BIG, BIG },
      { BIG, '"s"' },
      { '"s"', BIG },
      { BIG, "null" },
      { "null", BIG },
      { BIG, "true" },
      { "false", BIG },
      { BIG, "{}" },
      { "{}", BIG },
      { BIG, "[]" },
      { "[]", BIG },
      { BIG, '{"x":2}' },
      { '{"x":2}', BIG },
      { BIG, "[2]" },
      { "[2]", BIG },
      { "[" .. BIG .. "]", "[2]" },
      { "[2]", "[" .. BIG .. "]" },
      { "[" .. BIG .. "]", "null" },
      { "[" .. BIG .. "]", '{"1":2}' },
      { "[1," .. BIG .. ",3.0]", "[4]" },
      { "[4]", "[1," .. BIG .. ",3.0]" },
      { "[" .. BIG .. "," .. BIG .. "]", "[2," .. BIG .. ",5]" },
      { '{"x":' .. BIG .. "}", '{"y":2}' },
      { '{"x":{"y":[0,' .. BIG .. "]}}", '{"x":{"y":[0,2]}}' },
      { '{"x":{"y":[0,2]}}', '{"x":{"y":[0,' .. BIG .. "]}}" },
      { BIG, "2", "1.0" },
      { "1.0", BIG, "2" },
      { BIG, "2", BIG },
      { "2", BIG, "[3.0]" },
      { "[" .. BIG .. "]", '"s"', "[2]" },
    }) do
      local members = {}
      for i, v in ipairs(case) do
        members[i] = '"a":' .. v
      end
      for _, shape in ipairs({ "{%s}", '[{"b":[%s]}]' }) do
        local inner = shape == "{%s}" and "%s" or "{%s}"
        local source = shape:format(inner:format(table.concat(members, ",")))
        local last = shape:format(inner:format(members[#members]))
        local value, only = decoded(source), decoded(last)
        assert.same(only, value, source)
        assert.same({ last }, json_fmt.render(value, "compact"), source)
        assert.same(json_fmt.render(only, "lines"), json_fmt.render(value, "lines"), source)
      end
    end
  end)

  it("a number JSON does not allow does not take over the spelling before it", function()
    for source, want in pairs({
      ['{"a":99999999999999999999,"a":007}'] = '{"a":7}',
      ['{"a":1.10,"a":01.1}'] = '{"a":1.1}',
      ['{"a":[1e400],"a":[0x1F]}'] = '{"a":[31]}',
    }) do
      assert.same({ want }, json_fmt.render(decoded(source), "compact"), source)
    end
  end)

  it("a copy and infer show the last value, not the big one before it", function()
    local source = { '{"a":99999999999999999999,"a":2.5,"b":[1e400],"b":["x"]}' }
    local got = run("JSON compact --split", source)
    assert.same({ '{"a":2.5,"b":["x"]}' }, got)
    got = run("JSON infer", source)
    local schema = decoded(table.concat(got, "\n"))
    assert.equals("number", schema.properties.a.type)
    assert.equals("string", schema.properties.b.items.type)
  end)

  it("the last value counts, with its own spelling", function()
    for source, want in pairs({
      ['{"a":1.10,"a":1.1}'] = '{"a":1.1}',
      ['{"a":1.1,"a":1.10}'] = '{"a":1.10}',
      ['{"a":[1.10,2.0],"a":[3]}'] = '{"a":[3]}',
      ['{"a":{"x":1.10},"a":{"x":1}}'] = '{"a":{"x":1}}',
      ['{"a":[1.10],"a":null}'] = '{"a":null}',
      ['{"a":{"x":1.10},"a":"s"}'] = '{"a":"s"}',
    }) do
      assert.same({ want }, json_fmt.render(decoded(source), "compact"), source)
    end
    assert.is_nil(getmetatable(require("lib.lua.null").NULL).__yaml_raw)
  end)
end)

describe("a number JSON does not allow", function()
  after_each(function()
    vim.cmd("silent! %bwipeout!")
  end)

  -- All of these are read by `vim.json.decode`.
  local INVALID = {
    "007",
    "-01",
    "00",
    "01.5",
    "0x1F",
    "-0x1F",
    "0x1p3",
    "0x1FFFFFFFFFFFFFFFFF",
    "+1",
    "1.",
    "-.5",
    "NaN",
    "nan",
    "-NaN",
    "Infinity",
    "-Infinity",
    "inf",
  }

  it("is not written back; the message names line, key and number", function()
    for _, n in ipairs(INVALID) do
      local source = { '{"ok": 1.10,', ('"list": [1, {"k":\t%s}]}'):format(n) }
      local want = ('line 2: %s is not a JSON number (key "list.2.k")'):format(n)
      for _, cmd in ipairs({ "JSON pretty", "JSON lines", "JSON to yaml", "JSON filter --tree" }) do
        local got, msgs = run(cmd, source, EVERYTHING)
        assert.same(source, got, cmd .. " " .. n)
        assert.is_not_nil(msgs:find(want, 1, true), msgs)
        assert.matches("nothing written", msgs)
      end
    end
    assert_refused({ "[", "007]" }, 'line 2: 007 is not a JSON number %(key "1"%)')
  end)

  it("is refused as the whole document", function()
    assert_refused({ "", "007" }, "line 2: 007 is not a JSON number %-%-")
  end)

  it("in a range, the line is the one of the file", function()
    local source = { "text", '{"a":1,', '"b":0x1F}' }
    local got, msgs = run("2,3JSON", source)
    assert.same(source, got)
    assert.matches("line 3: 0x1F is not", msgs)
  end)

  it("can be looked at, with a warning", function()
    local got, msgs = run("JSON lines --split", { '{"a":007,"b":NaN,"c":0x1F}' })
    assert.same({ "a: 7", "b: nan", "c: 31" }, got)
    assert.matches('line 1: 007 is not a JSON number %(key "a"%)', msgs)
    assert.is_nil(msgs:find("nothing written", 1, true))
    assert.same({ '{"a":7}' }, (run("JSON compact --split", { '{"a":007}' })))
  end)

  it("ndjson leaves the line as it is and names it", function()
    local got, msgs = run("JSON ndjson", { "[1.0]", '{"a":007}' })
    assert.same({ "[", "  1.0", "]", '{"a":007}' }, got)
    assert.matches("line 2: 007 is not a JSON number", msgs)
  end)

  it("true, false, null and every JSON number pass", function()
    local source = "[true,false,null,0,-0,0.0,10,-1.5e+3,1E-7]"
    local got, msgs = run("JSON compact", { source })
    assert.same({ source }, got)
    assert.equals("", msgs)
  end)

  it("text behind a NUL character is not dropped", function()
    assert_refused({ "[1]", "\0 [2]" }, "line 2: a NUL character")
  end)

  it("what the decoder refuses stays refused, with the scope untouched", function()
    for _, text in ipairs({ "[1,]", '{"a":1,}', "[.5]", "[1] // c", "[1,/* c */2]", "[1_000]" }) do
      for _, cmd in ipairs({ "JSON pretty", "JSON lines --split" }) do
        local got, msgs = run(cmd, { text })
        assert.same({ text }, got)
        assert.matches("decode failed", msgs)
      end
    end
  end)
end)

describe("data.format.json: random documents", function()
  -- The generator knows the compact text it expects: keys are sorted, numbers stay as written.
  local seed = tonumber(vim.env.DATA_SPEC_SEED) or (vim.uv.hrtime() % 2 ^ 31)
  local state = seed
  local function random(n)
    state = (state * 1103515245 + 12345) % 2 ^ 31
    return math.floor(state / 2 ^ 31 * n) + 1
  end
  local function pick(list)
    return list[random(#list)]
  end
  local function digits(n)
    local out = {}
    for i = 1, random(n) do
      out[i] = tostring(random(10) - 1)
    end
    return table.concat(out)
  end
  local function a_number()
    local text = pick({ "", "-" }) .. pick({ "0", tostring(random(9)) .. digits(20) })
    if random(2) == 1 then
      text = text .. "." .. digits(22)
    end
    if random(3) == 1 then
      text = text .. pick({ "e", "E" }) .. pick({ "", "+", "-" }) .. digits(3)
    end
    return text
  end
  local SPACES = { "", " ", "\n", "\r\n", "\t  " }
  local LEAVES = { '"1.10"', '"[1.0,{\\"a\\":2.0"', '"\\\\"', '""', "null", "true", "{}", "[]" }

  ---@param depth integer
  ---@param twice? boolean # keys may come twice; `compact` has the last one only
  ---@return string source
  ---@return string compact
  local function document(depth, twice)
    local kind = depth == 0 and 3 or random(4)
    if kind > 2 then
      local leaf = random(3) == 1 and pick(LEAVES) or a_number()
      return leaf, leaf
    end
    local source, compact, place = {}, {}, {}
    for i = 1, random(5) do
      local s, c = document(depth - 1, twice)
      local name = twice and random(3) or i
      local key = kind == 1 and ('"k%d"'):format(name) or nil
      source[i] = pick(SPACES) .. (key and (key .. pick(SPACES) .. ":") or "") .. pick(SPACES) .. s
      if key then
        place[name] = key .. ":" .. c
      else
        compact[i] = c
      end
    end
    for name = 1, 5 do
      compact[#compact + 1] = place[name]
    end
    local open, close = unpack(kind == 1 and { "{", "}" } or { "[", "]" })
    return open .. table.concat(source, ",") .. pick(SPACES) .. close,
      open .. table.concat(compact, ",") .. close
  end

  it("every number comes back as it was written", function()
    print(("json_spelling_spec: DATA_SPEC_SEED=%d"):format(seed))
    for i = 1, 400 do
      local source, compact = document(5)
      local where = ("document %d of DATA_SPEC_SEED=%d: %s"):format(i, seed, source)
      if source:find("^[{%[]") then
        local value, err = json_fmt.decode(source)
        assert(not err, where)
        assert.same({ compact }, json_fmt.render(value, "compact"), where)
      end
    end
  end)

  it("of a key that comes twice only the last one is left", function()
    print(("json_spelling_spec: DATA_SPEC_SEED=%d"):format(seed))
    local found = 0
    for i = 1, 600 do
      local source, compact = document(4, true)
      local where = ("document %d of DATA_SPEC_SEED=%d: %s"):format(i, seed, source)
      if source:find("^[{%[]") then
        local value, err, notes = json_fmt.decode(source)
        assert(not err, where)
        found = found + (notes.problem and 1 or 0)
        local only = decoded(compact)
        assert.same(only, value, where)
        assert.same({ compact }, json_fmt.render(value, "compact"), where)
        assert.same(json_fmt.render(only, "lines"), json_fmt.render(value, "lines"), where)
      end
    end
    assert.is_true(found > 50, "documents with such a key: " .. found)
  end)
end)
