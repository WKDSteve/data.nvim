-- `--reg` and `--out-reg` against the REAL clipboard of the machine (task data.nvim/abnahme-runde-data-nvim-im-echten-
-- editor, the points of "--reg und --out-reg mit dem echten Systemclipboard"). data.clipboard-memory checks the same
-- against an in-memory provider in every suite run; here another program copies JSON with Windows line ends (`copy`),
-- `:JSON pretty --reg` shows it formatted in a split without a stray CR, and what `:JSON compact --out-reg` writes is
-- read back as another program would paste it (`clipboard`).
-- It writes the clipboard of this machine, so it runs only on purpose, with `testing sheets run --live`; the suite does
-- not open it (TESTS/sheets_spec.lua). `clipboard = "real"`: testing.nvim keeps what the clipboard held and puts it
-- back when the run ends, after a failed step too. The last step waits until what `--out-reg` wrote is there: Neovim
-- copies through a detached program, which must not land after the old content was put back.
-- No network: `hosts` has to name one. `programs` are the clipboard tools Neovim may pick.
-- No `feature` (`data.source-target` has its sheet): without a clipboard tool it is a reported skip.
-- DRAFT (2026-12-25): never run yet.
return {
  id = "data.clipboard-real",
  title = "data.nvim: :JSON pretty --reg and :JSON compact --out-reg with the real clipboard",
  task = "data.nvim/abnahme-runde-data-nvim-im-echten-editor",
  engine = "rpc",
  clipboard = "real",
  live = {
    hosts = { "localhost" },
    programs = { "win32yank", "wl-copy", "wl-paste", "xclip" },
    cost = "nothing: no key, no network; the clipboard of this machine is written and put back afterwards",
  },
  sizes = { { rows = 40, cols = 100 } },
  requires = {
    { lua = [[vim.fn.has("clipboard") == 1]], reason = "Neovim finds no clipboard tool here" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.set("the buffer stays")
      _G.home = vim.api.nvim_get_current_buf()
      _G.home_text = function()
        return table.concat(vim.api.nvim_buf_get_lines(_G.home, 0, -1, false), "\n")
      end]],
    },
    {
      copy = '{\r\n"b":1,\r\n"a":{"x":"äöü"}\r\n}\r\n',
      note = "a browser or a ticket tool copied JSON, with Windows line ends",
    },
    { keys = ":JSON pretty --reg<CR>", note = "a bare --reg reads the clipboard" },
    {
      expect = [[vim.api.nvim_get_current_buf() ~= _G.home and vim.bo.buftype == "nofile" and vim.bo.filetype == "json"]],
      note = "a scratch split opened",
    },
    {
      expect = [[_G.text() == '{\n  "a": {\n    "x": "äöü"\n  },\n  "b": 1\n}']],
      note = "the JSON is formatted, umlauts kept",
    },
    { expect = [[not _G.text():find("\r", 1, true)]], note = "no ^M in it" },
    { expect = [[_G.home_text() == "the buffer stays"]], note = "the buffer is unchanged" },
    { keys = ":only<CR>" },

    { copy = "before the write", note = "something else in the clipboard" },
    { lua = [[_G.set('{\n  "b": 1,\n  "a": 2\n}', "json")]] },
    { keys = ":JSON compact --out-reg<CR>", note = "a bare --out-reg writes the clipboard" },
    {
      wait = [[_G.noted("wrote 1 line(s) to register '+'")]],
      timeout = 10000,
      note = "it says so",
    },
    {
      expect = [[_G.text() == '{\n  "b": 1,\n  "a": 2\n}']],
      note = "the source buffer is unchanged",
    },
    {
      clipboard = "text",
      match = '^{"a":2,"b":1}\n?$',
      timeout = 15000,
      note = "another program pastes the compact line (last on purpose: the copy has landed)",
    },
  },
  manual = {
    "In the own config :JSON filter, :YAML filter and :XML filter: the prompt and the list read well, the Apply/Discard float shows the whole diff and closes cleanly with both answers",
    "In the own config --reg and --out-reg react without a delay one notices",
  },
}
