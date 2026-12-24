---@module 'data.health'
--- `:checkhealth data` diagnostics.
---
--- Reports Neovim version, `lib.nvim` availability (required -- the command
--- layer is built on `lib.nvim.bindings.usercmd.composer`), and whether the
--- installed `lib.nvim` has `tables.path_flatten` (`lines`/`keys`, every
--- format), `lib.lua.yaml.encode` (`:YAML`), and `lib.lua.xml` (`:XML`) --
--- each only present from the version data.nvim shipped alongside the
--- feature that needs it. Also reports, purely informationally (never an
--- error -- all three are optional), whether `color_my_ascii` (fenced-block
--- scope), `pickers.nvim` (`:filter`) and `diff.nvim` (`:filter --preview`)
--- are present. Read-only: never mutates state.

local M = {}

--- Run the health check.
---@return nil
function M.check()
  local health = vim.health or require("health")
  local start = health.start or health.report_start
  local ok = health.ok or health.report_ok
  local warn = health.warn or health.report_warn
  local err = health.error or health.report_error
  local info = health.info or health.report_info

  start("data.nvim")

  if vim.fn.has("nvim-0.11") == 1 then
    ok("Neovim " .. tostring(vim.version()))
  else
    warn("data.nvim targets Neovim 0.11+", { "Upgrade Neovim to 0.11+" })
  end

  if pcall(require, "lib.nvim.bindings.usercmd.composer") then
    ok("lib.nvim detected (:JSON command layer)")
  else
    err("lib.nvim not found -- :JSON will fail to load", { 'Install "WKDSteve/lib.nvim"' })
  end

  local tables_ok, tables_mod = pcall(require, "lib.lua.tables")
  if tables_ok and vim.is_callable(tables_mod.path_flatten) then
    ok("lib.lua.tables.path_flatten available (:JSON/:YAML/:XML lines/keys)")
  else
    err(
      "lib.lua.tables.path_flatten not found -- lib.nvim is outdated",
      { "Update WKDSteve/lib.nvim to a version that ships tables.path_flatten" }
    )
  end

  local yaml_ok, yaml_mod = pcall(require, "lib.lua.yaml")
  if yaml_ok and vim.is_callable(yaml_mod.encode) then
    ok("lib.lua.yaml.encode available (:YAML pretty/lines/keys/sort)")
  else
    err(
      "lib.lua.yaml.encode not found -- lib.nvim is outdated",
      { "Update WKDSteve/lib.nvim to a version that ships yaml.encode" }
    )
  end

  local window_ok, window_mod = pcall(require, "lib.nvim.window")
  if window_ok and vim.is_callable(window_mod.open_scratch_split) then
    ok("lib.nvim.window.open_scratch_split available (--split / register-scope results)")
  else
    err(
      "lib.nvim.window.open_scratch_split not found -- lib.nvim is outdated",
      { "Update WKDSteve/lib.nvim to a version that ships window.open_scratch_split" }
    )
  end

  local xml_ok, xml_mod = pcall(require, "lib.lua.xml")
  if xml_ok and vim.is_callable(xml_mod.decode) and vim.is_callable(xml_mod.encode) then
    ok("lib.lua.xml available (:XML pretty/compact/lines/keys/sort)")
  else
    err(
      "lib.lua.xml not found -- lib.nvim is outdated",
      { "Update WKDSteve/lib.nvim to a version that ships lib.lua.xml" }
    )
  end

  info(
    "yaml/xml are deliberately minimal subsets (no anchors/flow-style/DTDs/namespaces) -- see docs/scope.md"
  )

  if pcall(require, "color_my_ascii") then
    ok(
      "color_my_ascii detected -- :JSON/:YAML/:XML scope to an enclosing fenced block when no range is given"
    )
  else
    info(
      "color_my_ascii not found (optional) -- fenced-block scope is unavailable, whole-buffer scope is used instead"
    )
  end

  if pcall(require, "pickers.refine") then
    ok("pickers.nvim detected -- :JSON/:YAML/:XML filter available")
  else
    info(
      "pickers.nvim not found (optional) -- :JSON/:YAML/:XML filter is unavailable; every other action still works"
    )
  end

  if require("data.preview").available() then
    ok("diff.nvim detected -- :filter --preview (before/after diff) available")
  else
    info(
      "diff.nvim not found (optional) -- :filter --preview is unavailable; filter itself works without it"
    )
  end
end

return M
