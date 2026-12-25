-- `--reg` and `--out-reg` on the clipboard, with a clipboard in memory (task data.nvim/abnahme-runde-data-nvim-im-
-- echten-editor, the points of "--reg und --out-reg mit dem echten Systemclipboard"). data.source-target checks where a
-- result goes; here the text itself is followed: JSON with Windows line ends and umlauts in, the compact line out, and
-- what the + register holds afterwards. `g:clipboard` is a table of the sheet that keeps the text in a variable: no
-- program starts, and the clipboard of the machine is neither read nor written. With the real one:
-- data.clipboard-real, only with `--live`.
-- No `feature` (`data.source-target` has its sheet).
-- DRAFT (2026-12-25): never run yet.
return {
  id = "data.clipboard-memory",
  title = "data.nvim: :JSON pretty --reg and :JSON compact --out-reg keep the text, with a clipboard in memory",
  task = "data.nvim/abnahme-runde-data-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 40, cols = 100 } },
  steps = {
    {
      lua = [[_G.CLIP = { lines = { "" }, regtype = "v" }
      local function copy(lines, regtype) _G.CLIP = { lines = lines, regtype = regtype } end
      local function paste() return { _G.CLIP.lines, _G.CLIP.regtype } end
      vim.g.clipboard = {
        name = "sheet-memory",
        copy = { ["+"] = copy, ["*"] = copy },
        paste = { ["+"] = paste, ["*"] = paste },
        cache_enabled = 0,
      }
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.set("the buffer stays")
      _G.home = vim.api.nvim_get_current_buf()
      _G.home_text = function()
        return table.concat(vim.api.nvim_buf_get_lines(_G.home, 0, -1, false), "\n")
      end]],
      note = "data.nvim, the clipboard is a variable",
    },
    {
      lua = [[_G.CLIP = { lines = { "{\r", '"b":1,\r', '"a":{"x":"äöü"}\r', "}\r", "" }, regtype = "V" }]],
      note = "a browser or a ticket tool copied JSON, with Windows line ends",
    },
    {
      expect = [[vim.fn.getreg("+"):find('"b":1,\r\n', 1, true) ~= nil]],
      note = "the + register holds it, line ends included",
    },
    { keys = ":JSON pretty --reg<CR>", note = "a bare --reg reads the clipboard" },
    {
      expect = [[vim.api.nvim_get_current_buf() ~= _G.home and vim.bo.buftype == "nofile" and vim.bo.filetype == "json"]],
      note = "a scratch split opened",
    },
    {
      expect = [[_G.text() == '{\n  "a": {\n    "x": "äöü"\n  },\n  "b": 1\n}']],
      note = "the JSON is formatted, umlauts kept, no ^M in it",
    },
    { expect = [[_G.home_text() == "the buffer stays"]], note = "the buffer is unchanged" },
    { keys = ":only<CR>" },

    {
      lua = [[_G.CLIP = { lines = { "before the write" }, regtype = "v" }
      _G.set('{\n  "b": 1,\n  "a": 2\n}', "json")]],
      note = "something else in the clipboard",
    },
    { keys = ":JSON compact --out-reg<CR>", note = "a bare --out-reg writes the clipboard" },
    { wait = [[_G.noted("wrote 1 line(s) to register '+'")]], note = "it says so" },
    {
      expect = [[vim.fn.getreg("+") == '{"a":2,"b":1}\n']],
      note = "the + register holds the compact line",
    },
    {
      expect = [[_G.CLIP.lines[1] == '{"a":2,"b":1}']],
      note = "and so does the clipboard behind it",
    },
    {
      expect = [[_G.text() == '{\n  "b": 1,\n  "a": 2\n}']],
      note = "the source buffer is unchanged",
    },
  },
}
