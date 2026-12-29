# Commands

`:JSON`, `:YAML`, `:XML`, `:Data`, each `[action] [args] [flags]` — range-aware:
a visual selection or an explicit `:N,M` range acts only on those lines; without
one, a matching fenced block under the cursor is the scope (see
[integrations.md](integrations.md)), else the whole buffer. All four are built on
`lib.nvim.bindings.usercmd.composer`, so every action and flag below also has
`<Tab>` completion.

| Invocation | Action |
| --- | --- |
| `:JSON` / `:YAML` / `:XML` | Same as `pretty` (the default action). |
| `pretty [indent]` | Pretty-print, multi-line. `indent` defaults to 2 (or `json.indent`/`yaml.indent`/`xml.indent`). |
| `compact` | Collapse onto one line. **JSON and XML only** — YAML's subset has no flow style to collapse into, see [scope.md](scope.md). |
| `lines [--sep=X]` | One `path: value` per leaf; nested keys joined with `.` (or `--sep`). For XML this flattens the raw `{tag, attrs, children}` tree — see [scope.md](scope.md). |
| `keys [--sep=X]` | Like `lines`, but only the paths — no values. |
| `sort [indent]` | Pretty-print with sorted object keys (JSON/YAML) or sorted attributes (XML). |
| `ndjson [indent]` | **`:JSON` only.** Pretty-print each line as its own JSON object, not the scope as one document. A line that fails to decode is left unchanged; the total skipped count is reported once. |
| `to yaml` | **`:JSON` only.** Convert the scope to YAML, in place. |
| `to json` | **`:YAML` only.** Convert the scope to JSON, in place. |
| `infer` | **`:JSON`/`:YAML` only.** Derive a JSON Schema (draft-07) from the document and show it as JSON in a scratch split (`--out-reg` for a register; never in place, `--inplace` is refused). Integers apart from other numbers; `required` = keys present; objects of one array merge, a key missing from one of them is optional; mixed kinds become `anyOf`; an empty table is `array`/`object` and merges into whichever it meets. |
| `filter [--sep=X] [--preview] [--tree]` | Interactively reduce the flattened `path`/`value` entries down to the ones matching a clause stack, replacing the scope with the survivors' `lines`-style text. **Requires [pickers.nvim](https://github.com/WKDSteve/pickers.nvim);** `--preview` additionally requires [diff.nvim](https://github.com/WKDSteve/diff.nvim). `--tree` (**JSON/YAML only**) writes the survivors as a pretty-printed document instead: the filter still runs on the flattened entries, but the result is rebuilt from the original tree, so Array and Map nodes keep their type (an array that lost elements is compacted, containers left empty are dropped). |

Every action also takes the source/target flags below.

## Source and target flags

Where the input comes from, and where the result goes. Available on every
action of every verb, in any order, alongside that action's own args/flags.

| Flag | What it does |
| --- | --- |
| `--reg` / `--reg=<name>` | Read the input from a register instead of the buffer. Bare `--reg` uses `register.default` (`+`, the system clipboard). |
| `--inplace` | Write the result back over the buffer scope. |
| `--split` | Write the result into a fresh scratch split (`target.split` picks the direction). |
| `--out-reg` / `--out-reg=<name>` | Write the result into a register. Bare `--out-reg` uses `register.default`. |

(`filter` takes two more of its own, `--preview`/`--no-preview` — see below.)

**Defaults follow the source.** A buffer or selection scope replaces itself
(`--inplace`); a register source opens a split (`--split`), because the point
of reading from a register is not to touch the buffer you happen to be sitting
in. So `:JSON pretty --reg=+` formats the clipboard into a new split and leaves
the current buffer alone, and plain `:JSON pretty` behaves exactly as it always
has.

```vim
:JSON pretty --reg=+          " format the clipboard into a scratch split
:JSON lines --split           " flatten this buffer, result beside it
:JSON compact --out-reg=+     " minify this buffer back onto the clipboard
:'<,'>JSON pretty --reg=+ --inplace  " paste the formatted clipboard over the selection
```

**Refusals, on purpose:**

- The three target flags are mutually exclusive — two at once is an error, not
  a ranking.
- `--reg --inplace` needs an explicit range or visual selection. Without one,
  "in place" would mean the whole buffer, and replacing an entire file with
  register contents is not something a formatting command should be able to do
  by accident.
- `--out-reg` refuses Vim's read-only registers (`:`, `.`, `%`, `#`, `=`) by
  name rather than failing inside `setreg`.
- An empty register is reported (`register '+' is empty`); nothing is written.
- `--reg==` (the expression register) is refused. Reading it would *evaluate*
  whatever expression it holds -- every other register read here is a plain
  text read, and `--reg` should not be the one that runs code.

**CRLF is normalized on the way in.** Clipboard text copied out of a browser
or ticket tool is usually CRLF-terminated, and a stray carriage return is an
artifact of where the text came from, not content. All three decoders tolerate
it, but anything that passes a line through verbatim does not -- `:JSON ndjson`
re-emits a line it could not decode exactly as found, which used to put a
literal `^M` in the result. A CR in the *middle* of a line is content and stays.

**`--out-reg` says what it did.** A register write is invisible, so it reports
`wrote 12 line(s) to register '+'` rather than looking like it did nothing.

**A leading UTF-8 byte-order mark** (common in text copied out of other tools)
is skipped; a rewritten scope no longer carries it.

**Nothing to write** is never written: a `:YAML` scope that holds no data (only
blank lines or comments) is refused, and so is a result of zero lines (`{}`
converted to YAML). The scope stays as it was. An older lib.nvim also drops keys
without a value, so a scope made of those alone is refused too.

**A number with a leading zero** (`id: 00123`) is written to JSON as the text `"00123"`, since
it is mostly a code and not a count.

**Empty objects and arrays** keep their form in `:JSON to yaml`: they are written as
`{}` and `[]`, since YAML reads a key or item without a value as `null`.

**A JSON object with the same key twice** (`{"a": 1, "a": 2}`) is not written
back: only the last value is read, the others would be gone. Every action that
replaces its input refuses it and names the line in the file and the key; `"a"` and
`"\u0061"` are the same key. With `--split` or `--out-reg` the result is made
anyway, with a warning, and `infer` works the same way. `ndjson` leaves such a line
as it is and reports it.

**Numbers JSON does not allow** are treated in the same way: the decoder reads
`007`, `0x1F`, `+1`, `1.`, `-.5`, `NaN` and `Infinity`, but another program may not,
or may read another value. So is text behind a NUL character, which the decoder
does not read. A comma before a closing bracket, a comment and `.5` are no JSON
for the decoder either: such a document is refused by every action.

**YAML comments** cannot be written back. `pretty`, `sort` and `filter --tree`
refuse to replace a commented input; with `--split` or `--out-reg` they write a
copy without the comments and say so. `to json` converts and says so too. A tab
in the indentation is refused. Comment detection needs a lib.nvim whose YAML
decoder notes them; with an older one the comments are dropped silently.

**XML in front of the root element** (the `<?xml ...?>` declaration, a DOCTYPE,
comments) is kept as it was by `pretty`, `sort` and `compact`. **XML comments** inside or
behind the root element cannot be written back: the same rule as for YAML applies.

**Tabs and line breaks in XML attribute values** follow XML's own rule. One typed literally into a
value is only a space to an XML reader: `pretty` and `sort` leave it as it stands (a long SVG
`d="..."` over several lines stays so), `compact` writes the space (one for a CR LF pair), and
`lines`, `keys` and `filter` read it as one. One written as a character reference (`&#9;`, `&#10;`,
`&#13;`) is part of the value and is written back as a reference. **A CR in text** is treated the same
way: `&#13;` stays a reference, a literal CR LF or CR is a line end and is written as LF.

**XML text beside elements** (`<p>Hello <b>you</b> <i>there</i></p>`) is written as it stands: an
indentation would become part of the text. The same holds inside `xml:space="preserve"`. An attribute
given twice in one element is refused, since one of its values would be lost.

**XML entity references** other than `&amp; &lt; &gt; &quot; &apos;` and numeric ones (`&nbsp;`,
or one a DOCTYPE defines) are not resolved; a rewrite would turn `&nbsp;` into `&amp;nbsp;`. It is
refused for the input itself and only warned about for a copy.

**Flow values and tags** (`[1, 2]`, `{a: 1}`, `!Ref`) are read as text, so
`to json` would write them as strings. It refuses to replace such an input and
names the line; with `--split` or `--out-reg` it writes the copy and says so.
Quoted strings (`"[1]"`) and comments are not affected. Write the value in block
style, without the tag, to convert in place.

**Read-only buffers** are perfectly good *sources* for `--split`/`--out-reg`.
Only the in-place write needs `'modifiable'`, and that is the only place it is
checked.

**Bare `:JSON`/`:YAML`/`:XML`/`:Data`** (no action) is in-place pretty-printing
over the same scope as `pretty`: a range or selection, else a matching fenced
block, else the whole buffer. Flags need an explicit action
(`:JSON pretty --split`).

**The result split** is a `nofile` scratch buffer, wiped when hidden, named
`data://json pretty (+) [1]` and modifiable so a line can be trimmed before
yanking it back. Each run opens its own — a second one never overwrites the
first. Its `'filetype'` is the result's format (`json`/`yaml`/`xml`), except
for `lines`/`keys`/`filter`, whose flattened `path: value` text is not a
document in any of the three (`filter --tree` writes a document and sets it).

**`lines`/`keys` render exactly one line per leaf**, so control characters in a
value are escaped: a newline shows as `\n`, a tab as `\t`, anything else in C0
as `\xNN`. That matters more than it sounds — the `message`, `error` and
`stack` fields of a support log are multi-line more often than not, and
without the escape a two-leaf document either failed to write at all or
arrived in a register as three lines. Backslashes are deliberately *not*
escaped, so a Windows path stays readable as `C:\Users\me`; `lines` is a
human-readable summary, not JSON to be parsed back.

**Numbers in `lines`/`filter`** are written as numbers, with no remark behind
them, so a line never turns a number into a string. They have the spelling of the
source (`1234567890123456789`, `1.10`, `1e3`, in YAML also `0x1A`).

**The spelling of a number** is kept wherever the document is written: `1.10`,
`1.0`, `1e3`, `-0`, `0.12345678901234567890` and `1e-400` come back as they were.
Two conversions differ: `to yaml` writes an exponent out where it can (`1e3`
becomes `1000`, `1e-7` stays), because many YAML readers take `1e3` for a string,
and `to json` writes `0x1F` as
`31`, `+5` as `5` and `.5` as `0.5`. A `:JSON filter` clause compares the value:
`1000` finds `1e3`, and `1.1` finds `1.10`.

**Numbers beyond 2^53** (64-bit IDs) do not fit a double. Their source digits are
kept, in every action and in `to yaml`/`to json`. A JSON document that is nothing
but such a number is refused, and so is `to json` for a YAML spelling of such a
number that JSON has no form for (`0x...`).

**`sort` vs `pretty`:** identical output today, for all three formats. Neither
JSON's nor YAML's decoder preserves the source's original key order, and both
encoders sort object keys by default; XML's encoder always sorts attribute names
and never reorders elements, so there's nothing a "sort" pass could change either.
`sort` stays its own route for discoverability and forward-compatibility (an
order-preserving JSON/YAML decoder would give it real meaning), documented in each
`data.format.*` module.

**`filter`:** opens `pickers.refine`'s own `vim.ui.select`/`vim.ui.input` prompt
to add a clause (`path`/`line` contains/excludes a term, `/pattern/` for a Lua
pattern instead of a plain substring); adding a clause reopens the prompt for
another, and cancelling it (`<Esc>`) is what commits the filter and replaces the
scope — cancelling the very *first* prompt, before any clause exists, aborts
instead and leaves the scope untouched. `line` matches against the same text
`lines` would have shown for that entry (`path: value`), so a clause can match
a value too, not just a path. A filter matching nothing also leaves the scope
untouched, with a warning. Without `pickers.nvim`, `filter` fails outright
instead of degrading, as `--preview` does without diff.nvim — see
[integrations.md](integrations.md).

**What `filter` does to the parts it keeps:**

- Without `--tree` the result is a list of texts, not a document, so the quotes
  of a string are gone. In YAML `'q'` becomes `q`, `~` becomes `null`, `''` becomes
  nothing, and the string `"~"` looks like a null.
- `--tree` on JSON keeps numbers as they were written, but not strings: the value
  is the same, its escapes may not be (`\u00e9` becomes `é`, `\/` becomes `/`).
- `--tree` on YAML keeps the spelling of scalars and quotes. It sorts the keys,
  drops blank lines and writes its own indentation. A form feed at the end of a
  line is dropped, and so is the carriage return in a file that mixes CRLF and LF:
  it has LF afterwards. A file that is CRLF throughout stays so.

**`filter --preview`:** show the result as a unified diff against the scope as
it stands, and write it only after an `Apply`/`Discard` prompt — so a filter
that removes more than you meant can be thrown away before it lands. Backed by
[diff.nvim](https://github.com/WKDSteve/diff.nvim); see
[integrations.md](integrations.md#diffnvim--filter---preview).

```vim
:JSON filter --preview     " diff the result, then decide
:JSON filter --no-preview  " skip it, even with preview.filter = true configured
```

`preview.filter = true` in [configuration.md](configuration.md) makes the
preview the default for every in-place `filter`; `--preview`/`--no-preview`
override it per invocation, and giving both is an error rather than a ranking.
Three more things it deliberately does:

- **Asked for and unavailable means nothing is written.** `--preview` without
  diff.nvim installed is an error, not a silent plain filter — the flag exists
  precisely so that nothing is replaced unseen.
- **`--preview` is a `filter` flag only,** so `:JSON pretty --preview` is an
  unknown-flag error rather than a flag that quietly does nothing. `filter` is
  the one action that *loses* data; the rest render the same document a
  different way, and the worst a bad one costs is an undo.
- **It applies to an in-place result only.** `--split`/`--out-reg` leave the
  scope where it is, so there is nothing to preview against; combining them
  warns rather than pretending.

**Why no `to xml`/`from xml`:** XML's decoded shape is a raw element tree
(`{tag, attrs, children}`), not a plain map/array like JSON/YAML — converting
either way would mean guessing a schema (which repeated sibling tag becomes an
array? which attribute becomes "the" value?). See [architecture.md](architecture.md).

## `:Data` — format auto-detected

`:Data pretty`/`lines`/`keys`/`sort`/`filter` are the same actions, minus the
ones that are already format-specific by nature (`compact`, `ndjson`, `to`) —
reaching for one of those already means knowing whether it's JSON, YAML or
XML, which is exactly the choice `:Data` exists to skip. The format comes
from, in order:

1. With `--reg`, the register's own first non-blank line: `{`/`[` is JSON,
   `<` is XML, a `---` marker / `- ` sequence item / `key:` mapping line is
   YAML. Neither the fenced block nor the filetype says anything about text
   that never came from this buffer, so neither is consulted in that case.
2. The enclosing fenced code block's language tag, when the cursor sits
   inside one, no explicit range was given, and `fenced_scope.enable` isn't
   `false` — same source as [integrations.md](integrations.md)'s
   `color_my_ascii.nvim` scope, just without a fixed language to look for.
3. The buffer's own `'filetype'` otherwise (a compound filetype like
   `yaml.docker-compose` is read by its first dotted component).

None of them found: no guess — `:Data` asks which format it is (JSON, YAML
or XML; lib.nvim's chooser, or your `vim.ui.select`), naming the buffer's
filetype (or the register), and goes on with the same range, scope or
register. Dismissing the question does nothing.

**Scope:** an explicit range (`:5,12JSON compact`) or visual selection
(`'<,'>YAML lines`) always wins. Without one: if the cursor sits inside a
matching ` ```json `/` ```yaml `/` ```xml ` fenced code block and
[color_my_ascii.nvim](https://github.com/WKDSteve/color_my_ascii.nvim) is
installed, that block's interior is the scope (see
[integrations.md](integrations.md)); otherwise the whole buffer. Either way,
only the resolved lines are decoded and replaced — unless `--reg` names a
register as the input instead, in which case the buffer is not read at all and
the range (if any) only says where an `--inplace` result would go. See
[Source and target flags](#source-and-target-flags).

**Errors:** malformed input in the resolved scope leaves the buffer untouched and
reports a notification (`[data] JSON decode failed: ...`) instead of partially
overwriting anything.
