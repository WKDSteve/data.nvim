# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in data.nvim and where to read
more. How to use the commands is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Formats and data](#formats-and-data)
- [Neovim](#neovim)
- [Tools and libraries](#tools-and-libraries)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Action** | What a command does with the data: `pretty`, `compact`, `lines`, `keys`, `sort`, `ndjson`, `to`, `infer`, `filter`. Not every format has all of them. | [commands.md](commands.md) |
| **Scope** | The lines an action works on: a range or selection, else the enclosing fenced block, else the whole buffer. | [commands.md](commands.md#data--format-auto-detected) |
| **Source and target** | Where the input comes from (the scope, or a register with `--reg`) and where the result goes (`--inplace`, `--split`, `--out-reg`). | [commands.md](commands.md#source-and-target-flags) |
| **Format detection** | `:Data` picks JSON, YAML or XML itself, from the register text, the fenced block or the filetype, and asks if none says. | [commands.md](commands.md#data--format-auto-detected) |
| **`pretty` / `compact`** | Multi-line with indentation, or collapsed onto one line (JSON and XML). | [commands.md](commands.md) |
| **`lines` / `keys`** | Flatten nested data to one `path: value` line per leaf, or only the paths. A readable summary, not a format to parse back. | [commands.md](commands.md) |
| **Leaf, path** | A leaf is a value with nothing nested below it; its path is the chain of keys and indexes to it, joined with `.` or `--sep`. | [architecture.md](architecture.md) |
| **`sort`** | Pretty-print with sorted keys (JSON, YAML) or attributes (XML). Today the output equals `pretty`. | [commands.md](commands.md) |
| **`to yaml` / `to json`** | Converts the scope between JSON and YAML. There is no conversion to or from XML. | [scope.md](scope.md#does-not-yet) |
| **`infer`** | Derives a JSON Schema from an example JSON or YAML document and shows it in a split. | [commands.md](commands.md) |
| **`filter`, clause** | Keeps only the leaves that match a stack of conditions on path or line (contains, excludes, Lua pattern), built at a prompt. | [commands.md](commands.md) |
| **`filter --tree`** | Writes the filtered result as a JSON or YAML document rebuilt from the original, not as `path: value` lines. | [commands.md](commands.md) |
| **Preview** (`--preview`) | Shows the filter result as a diff and writes only after `Apply`. | [integrations.md](integrations.md#diffnvim--filter---preview) |

## Formats and data

| Term | Meaning here | More |
| --- | --- | --- |
| **NDJSON** | One JSON document per line, typical for logs. `:JSON ndjson` formats each line on its own and leaves undecodable lines as they are. | [commands.md](commands.md) |
| **JSON Schema** (draft-07) | Description of the shape of a JSON document; the output of `infer`. | [json-schema.org](https://json-schema.org/) |
| **YAML subset** | The YAML read here is deliberately small: no anchors, flow style or block scalars. Comments cannot be written back. | [scope.md](scope.md) |
| **XML element tree** | XML is handled as `{tag, attrs, children}`, not as a JSON-like object, so paths look like `children.1.attrs.id`. Namespaces are not resolved, a DOCTYPE is skipped. | [architecture.md](architecture.md) |
| **Null** | An explicit `null` in JSON or YAML, kept as a value so that a key is not lost. | [architecture.md](architecture.md) |
| **Number spelling** | Numbers are written back as the source had them (`1.10`, `1e3`), and those a double cannot hold, such as 64-bit IDs, are not rounded. | [commands.md](commands.md) |
| **CRLF** | Windows line ending; removed from register input. | [MDN](https://developer.mozilla.org/en-US/docs/Glossary/CRLF) |
| **BOM** (byte order mark) | Invisible bytes at the start of some UTF-8 text; skipped on input, and a rewritten scope no longer has them. | [Unicode FAQ](https://www.unicode.org/faq/utf_bom.html) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Range** | The lines a command acts on, from a Visual selection or `:N,M`. It overrides the other scopes. | [`:help cmdline-ranges`](https://neovim.io/doc/user/cmdline/#cmdline-ranges) |
| **Register** | Neovim's named clipboards. `+` is the system clipboard and the default of `--reg` and `--out-reg`. The expression register is refused. | [`:help registers`](https://neovim.io/doc/user/change/#registers) |
| **Scratch split** | A new window with a throwaway buffer holding the result, named `data://...`. | [commands.md](commands.md#source-and-target-flags) |
| **Fenced block** | A code block between three backticks, as in Markdown; with color_my_ascii.nvim it becomes the scope. | [integrations.md](integrations.md) |
| **Health check** | `:checkhealth data`: reports dependencies and optional integrations. | [health.md](health.md) |

## Tools and libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **color_my_ascii.nvim** | Tells data.nvim which fenced block the cursor is in; optional. | [integrations.md](integrations.md) |
| **pickers.nvim** | Its `refine` filter stack runs `filter`; required for that action only. | [integrations.md](integrations.md) |
| **diff.nvim** | Draws the diff of `filter --preview`; required for that flag only. | [integrations.md](integrations.md) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
