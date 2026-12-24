![data-nvim](assets/icons/data-nvim/png/data-nvim-128.png)

> **Beta stage — active development.** This repository is past its first shape and in
> active use, but the surface is not frozen: breaking changes are still possible. Pin a
> commit or tag if you depend on it.

# data.nvim

```
██████╗  █████╗ ████████╗ █████╗
██╔══██╗██╔══██╗╚══██╔══╝██╔══██╗
██║  ██║███████║   ██║   ███████║
██║  ██║██╔══██║   ██║   ██╔══██║
██████╔╝██║  ██║   ██║   ██║  ██║
╚═════╝ ╚═╝  ╚═╝   ╚═╝   ╚═╝  ╚═╝
                                               .nvim
```

> Pairs well with [pickers.nvim](https://github.com/WKDSteve/pickers.nvim) —
> `:JSON`/`:YAML`/`:XML filter` is built on its `pickers.refine`.

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Neovim](https://img.shields.io/badge/Neovim-0.11%2B-57A143?logo=neovim&logoColor=white)](https://neovim.io)
[![Lua](https://img.shields.io/badge/Lua-5.1%2FLuaJIT-2C2D72?logo=lua&logoColor=white)](https://www.lua.org)
![Status](https://img.shields.io/badge/status-beta-orange)
[![wkd](https://img.shields.io/badge/wkd-family-c6ff3d)](https://wkdsteve.github.io/wkd/p/data/)

> Part of the [wkd](https://wkdsteve.github.io/wkd/) family — see this plugin's [page](https://wkdsteve.github.io/wkd/p/data/) on the site.

Format and filter structured data (JSON, YAML, XML) in place, in the buffer or a
visual selection — `pretty`, `compact` (JSON/XML), `lines` to flatten nested keys
onto one `path: value` per line, `keys` for just the paths.

Or without touching the buffer at all: `:JSON pretty --reg=+` formats whatever
you last copied into a scratch split, and `--inplace`/`--split`/`--out-reg`
say where any result should go.

## Table of contents

- [Documentation](#documentation)
- [License](#license)

---

## Documentation

Start at [docs/README.md](docs/README.md) — what's where, and which question each page
answers.

**The Basics**

- [Requirements](docs/requirements.md) — Neovim version and required plugins.
- [Installation](docs/installation.md) — plugin managers and load-trigger variants.
- [Quickstart](docs/quickstart.md) — the first thing to run after installing.

**Configuration**

- [What you get with the defaults](docs/what-you-get.md) — the handful of things that matter on day one.
- [All options](docs/configuration.md) — every `setup()` option and its default.
- [Commands](docs/commands.md) / [Bindings cheatsheet](docs/BINDINGS.md)

**Integrations**

- [Optional integrations](docs/integrations.md) — fenced-block scope via color_my_ascii.nvim.

**The Rest**

- [What it does and what not](docs/scope.md) — JSON, YAML, and XML today; what's still planned.
- [Why it does it that way](docs/architecture.md)
- [Health check](docs/health.md) — what `:checkhealth data` reports, line by line.
- [Glossary](docs/GLOSSARY.md) — the words used in the commands and docs.
- [Contributing](docs/CONTRIBUTING.md)
- [Feedback](https://github.com/WKDSteve/data.nvim/issues)

`:help data` is the same reference inside the editor.

---

## License

data.nvim is released under the [MIT License](https://opensource.org/licenses/MIT) — see [LICENSE](LICENSE).

<!-- connections:begin (written by the app-icons tool of the workshop; change integrations.json there, not this block) -->
## Connections

![data.nvim: what it uses and what uses it](assets/graphs/data.nvim.png)

**Uses**

- [color_my_ascii.nvim](https://github.com/WKDSteve/color_my_ascii.nvim): data.nvim asks color_my_ascii.nvim for the fenced block under the cursor and takes its language as the data format (`fences.block_at`). ([picture](assets/graphs/pair/data.nvim--color_my_ascii.nvim.png))
- [diff.nvim](https://github.com/WKDSteve/diff.nvim): The preview of data.nvim (`data.preview`) is available when diff.nvim is installed. ([picture](assets/graphs/pair/data.nvim--diff.nvim.png))
- [pickers.nvim](https://github.com/WKDSteve/pickers.nvim): The filter of data.nvim runs through the refine step of pickers.nvim (`pickers.refine`) when it is installed. ([picture](assets/graphs/pair/data.nvim--pickers.nvim.png))
- [lib.nvim](https://github.com/WKDSteve/lib.nvim): the shared base of the plugins.

**Used by**

- [ai.nvim](https://github.com/WKDSteve/ai.nvim): With data.nvim installed, ai.nvim can add the structured data around the cursor (JSON, YAML, XML) to the context it sends. ([picture](assets/graphs/pair/ai.nvim--data.nvim.png))
<!-- connections:end -->
