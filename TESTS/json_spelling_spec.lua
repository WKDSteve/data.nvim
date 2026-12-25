-- TESTS/json_spelling_spec.lua -- a JSON number that is not touched keeps the spelling of its source
-- (`data.util.json_numbers`), in every command that writes the document back.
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

  ---@return string source
  ---@return string compact
  local function document(depth)
    local kind = depth == 0 and 3 or random(4)
    if kind > 2 then
      local leaf = random(3) == 1 and pick(LEAVES) or a_number()
      return leaf, leaf
    end
    local source, compact = {}, {}
    for i = 1, random(5) do
      local s, c = document(depth - 1)
      local key = kind == 1 and ('"k%d"'):format(i) or nil
      source[i] = pick(SPACES) .. (key and (key .. pick(SPACES) .. ":") or "") .. pick(SPACES) .. s
      compact[i] = (key and (key .. ":") or "") .. c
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
end)
