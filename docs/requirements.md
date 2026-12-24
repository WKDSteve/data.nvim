# Requirements

- Neovim **0.11+** (the minimum of `lib.nvim`).
- [`lib.nvim`](https://github.com/WKDSteve/lib.nvim) — **hard dependency**, not
  optional. data.nvim's `:JSON`/`:YAML`/`:XML` commands are built on
  `lib.nvim.bindings.usercmd.composer`; `lines`/`keys` need `lib.lua.tables.path_flatten`,
  `:YAML` needs `lib.lua.yaml.encode`, and `:XML` needs `lib.lua.xml` (all ship with
  lib.nvim as of the version released alongside the data.nvim feature that needs them —
  `:checkhealth data` reports any of them missing explicitly rather than failing
  silently).

No external CLI tools, no other plugins required.
[`color_my_ascii.nvim`](https://github.com/WKDSteve/color_my_ascii.nvim) is an
optional soft dependency for fenced-block scope
([integrations.md](integrations.md)) — its absence is a silent, total no-op.
[`pickers.nvim`](https://github.com/WKDSteve/pickers.nvim) is an optional
dependency required for exactly one action, `:JSON`/`:YAML`/`:XML filter`
([integrations.md](integrations.md)) — every other command works without it.
[`diff.nvim`](https://github.com/WKDSteve/diff.nvim) is optional in the same
way, for exactly one flag: `filter --preview`
([integrations.md](integrations.md)) — plain `filter` works without it. The
default `preview.view = "inline"` works with any diff.nvim; the side-by-side
views need `ff2f424` or newer.
