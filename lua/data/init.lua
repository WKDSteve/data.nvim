---@module 'data'
--- Public facade for data.nvim: `setup()` plus the range-aware `run()`/
--- `convert()` actions every `:JSON`/`:YAML`/`:XML` route calls into.
---
--- Every action takes the same two decisions before it does any work:
--- *where does the input come from* (`data.scope.source`: the buffer scope,
--- or a register via `--reg`) and *where does the result go*
--- (`data.scope.sink`: `--inplace`, `--split`, `--out-reg`, defaulting to
--- whichever matches the source). Decode/render in between is unchanged and
--- knows about neither.

local config = require("data.config")
local formats = require("data.format")
local source_scope = require("data.scope.source")
local sink_scope = require("data.scope.sink")
local strip_bom = require("data.util.bom")
local json_numbers = require("data.util.json_numbers")
local raw_notify = require("lib.nvim.notify").create("[data]")

local M = {}

---@internal
--- Namespace for the extmark `M.filter` anchors its scope to across the
--- interactive `pickers.refine` prompt -- see that function's own comment
--- for why a plain `s0`/`e0` line pair isn't enough there.
local FILTER_NS = vim.api.nvim_create_namespace("data.nvim/filter")

---@internal
--- `vim.notify` at ERROR level ultimately reaches `nvim_err_writeln`; called
--- synchronously from inside a usercmd handler invoked via `vim.cmd()` (a
--- script, a macro, a test), that surfaces as a raw "Vim:..." error from the
--- *caller's* `vim.cmd()` instead of a clean notification -- the exact
--- failure mode lib.nvim's own composer defers past with `vim.schedule` (see
--- `lib.nvim.bindings.usercmd.composer`'s `make_deferred_notify`). `M.run`/
--- `M.convert` are reached the same way (a route handler calling straight
--- through), so they need the same deferral.
local notify = {
  error = function(msg)
    vim.schedule(function()
      raw_notify.error(msg)
    end)
  end,
  warn = function(msg)
    vim.schedule(function()
      raw_notify.warn(msg)
    end)
  end,
  info = function(msg)
    vim.schedule(function()
      raw_notify.info(msg)
    end)
  end,
}

---@internal
--- Surface a `Data.Problem` from `data.scope.source`/`data.scope.sink`,
--- which report failures rather than notifying themselves (see those
--- modules' doc comments). `prefix` names the action when the message alone
--- wouldn't ("JSON filter: ...").
---@param problem Data.Problem|nil
---@param prefix? string
---@return nil
local function report(problem, prefix)
  if not problem then
    return
  end
  local msg = (prefix or "") .. problem.msg
  if problem.level == "warn" then
    notify.warn(msg)
  else
    notify.error(msg)
  end
end

---@internal
--- Resolve a per-invocation option against its configured default. Falls
--- back on `nil` OR an empty string: the composer's `--sep=` flag (no value
--- after the `=`) parses to `""`, which is truthy in Lua and would
--- otherwise silently win over the configured separator instead of falling
--- back to it.
---@param v any
---@param default any
---@return any
local function opt_or_default(v, default)
  if v == nil or v == "" then
    return default
  end
  return v
end

---@internal
--- Resolve `opts.indent` the same way `opt_or_default` does, but also warn
--- distinctly when a value WAS given and is invalid (not a positive
--- number), rather than silently falling back to `default` the same way an
--- omitted indent already does -- `format/{json,xml,yaml}.lua`'s own
--- `render` clamps an invalid indent to 2 too, but has no notify channel of
--- its own to tell "you typed something wrong" apart from "you typed
--- nothing", so that distinction has to happen here, before `render` ever
--- sees it.
---@param v any
---@param default integer
---@return integer
local function resolve_indent(v, default)
  if v == nil or v == "" then
    return default
  end
  if type(v) ~= "number" or v < 1 then
    notify.warn(("invalid indent %s -- using %d instead"):format(vim.inspect(v), default))
    return default
  end
  return v
end

--- Call `fn(a, b, c)` guarded by `pcall`, collapsing an unexpected runtime
--- error into the same `nil, err` shape `formatter.decode`/`formatter.render`
--- already use. Neither `lib.lua.xml`/`lib.lua.yaml`'s decoders/encoders nor
--- `lib.nvim.json`'s null-normalization throw under normal use, but each has
--- (or had) a recursion-depth guard as its only defense against a
--- pathologically deep document -- this is the belt to that suspenders, so a
--- gap in one of those guards surfaces here as a clean notification instead
--- of a raw Vim error escaping past the caller's `vim.cmd()`. Shared with
--- `data.filter` (see `data.util.safe_call`'s own doc comment for why this
--- isn't `lib.nvim.safe_api.safe_call` instead).
local safe_call = require("data.util.safe_call")

---@internal
--- Shared prelude for `run`/`convert`/`filter`: resolve where the input
--- comes from and where the result goes, in that order (the target's
--- default depends on the source). Already notifies on failure, so callers
--- only need to check for a nil source.
---
--- Note what is NOT checked here any more: `modifiable`. It used to gate
--- every invocation, which was wrong the moment a result could go somewhere
--- other than the buffer -- a read-only buffer is a perfectly good source
--- for `--split`/`--out-reg`. The check moved into the in-place write in
--- `data.scope.sink`, which is the only place it actually applies.
---@param bufnr integer
---@param cmd Lib.UserCommand.Args
---@param fmt string|nil
---@param flags Data.IOFlags|nil
---@return Data.Source|nil source
---@return Data.Sink|nil sink
local function resolve_io(bufnr, cmd, fmt, flags)
  local source, sproblem = source_scope.resolve(bufnr, cmd, fmt, flags)
  if not source then
    report(sproblem)
    return nil, nil
  end
  if source.note then
    notify.warn(source.note)
  end

  local sink, kproblem = sink_scope.resolve(source, flags or {})
  if not sink then
    report(kproblem)
    return nil, nil
  end

  return source, sink
end

---@internal
--- Render modes whose output is flattened `path: value` text rather than a
--- document in the source format -- a `--split` result buffer must not
--- claim `'filetype'` json/yaml/xml for those.
---@type table<string, true>
local TEXT_MODES = { lines = true, keys = true, filter = true }

---@internal
--- Hand `lines` to the resolved target and report whatever came back.
---@param sink Data.Sink
---@param source Data.Source
---@param lines string[]
---@param fmt string
---@param mode string
---@param prefix? string # passed through to `report`
---@return nil
local function deliver(sink, source, lines, fmt, mode, prefix)
  -- An empty result (an empty JSON object rendered as YAML) would delete the scope in place.
  if #lines == 0 then
    notify.warn((prefix or "") .. "the result is empty -- nothing written")
    return
  end
  local ok, problem, note = sink_scope.write(sink, source, lines, {
    filetype = (not TEXT_MODES[mode]) and fmt or nil,
    label = ("%s %s%s"):format(fmt, mode, source.reg and (" (" .. source.reg .. ")") or ""),
  })
  if not ok then
    report(problem, prefix)
    return
  end
  if note then
    -- A register target writes nothing visible; say what happened, or the
    -- command looks like it silently did nothing at all.
    notify.info((prefix or "") .. note)
  end
end

---@internal
--- Whether this invocation should preview before writing. `--preview` and
--- `--no-preview` win over the configured default, in that order of
--- explicitness; giving both is a contradiction rather than a ranking.
---@param flags Data.IOFlags
---@return boolean|nil wanted
---@return Data.Problem|nil problem
local function preview_wanted(flags)
  if flags.preview and flags.no_preview then
    return nil, { msg = "--preview / --no-preview are mutually exclusive", level = "error" }
  end
  if flags.no_preview then
    return false, nil
  end
  if flags.preview then
    return true, nil
  end
  return config.get("preview.filter") == true, nil
end

---@internal
--- `:JSON ndjson`: treat each non-blank line of the input as its own JSON
--- object (rather than the whole input as one document) and pretty-print
--- it. A line that fails to decode, or that could only be written back with a
--- loss, is left completely unchanged -- one bad line in a log dump shouldn't
--- block reformatting the rest -- and the total skipped is reported once as a
--- single warning afterwards.
---@param formatter Data.Formatter
---@param fmt string
---@param src string[]
---@param opts Data.RenderOpts
---@param first_line integer # number of the first line, for messages
---@return string[] out
local function run_ndjson(formatter, fmt, src, opts, first_line)
  -- Hoisted out of the loop below -- this is the one loop in the plugin
  -- whose iteration count scales with user input (ndjson line count), so a
  -- per-line table-field lookup is worth avoiding here specifically.
  local decode, render = formatter.decode, formatter.render

  local out, skipped = {}, 0
  local unwritable, first_problem = 0, nil
  for i, line in ipairs(src) do
    if i == 1 then
      line = strip_bom(line)
    end
    if line:find("%S") then
      local value, derr, notes = safe_call(decode, line)
      local rendered, rerr
      if not derr then
        if notes and notes.problem then
          rerr = json_numbers.describe(notes.problem, first_line + i - 2)
        else
          opts.spelled = notes and notes.spelled
          rendered, rerr = safe_call(render, value, "pretty", opts)
        end
      end
      if rendered and not rerr then
        table.move(rendered, 1, #rendered, #out + 1, out)
      else
        skipped = skipped + 1
        if not derr then
          unwritable = unwritable + 1
          first_problem = first_problem or rerr
        end
        out[#out + 1] = line
      end
    else
      out[#out + 1] = line
    end
  end

  if skipped > 0 and unwritable > 0 then
    notify.warn(
      ("%s ndjson: %d line(s) left unchanged, %d of them decoded but could not be written back (%s)"):format(
        fmt:upper(),
        skipped,
        unwritable,
        tostring(first_problem)
      )
    )
  elseif skipped > 0 then
    -- A high skip ratio usually means the scope isn't actually ndjson at
    -- all (wrong command, wrong range) rather than "a few bad lines in an
    -- otherwise good log dump" -- the message should say so instead of
    -- reading identically at 1-of-500 and 450-of-500.
    local total = #src
    if total > 0 and (skipped / total) >= 0.5 then
      notify.warn(
        ("%s ndjson: %d/%d line(s) (%d%%) could not be decoded -- this scope may not actually be ndjson"):format(
          fmt:upper(),
          skipped,
          total,
          math.floor((skipped / total) * 100)
        )
      )
    else
      notify.warn(
        ("%s ndjson: %d line(s) could not be decoded and were left unchanged"):format(
          fmt:upper(),
          skipped
        )
      )
    end
  end

  return out
end

---@internal
--- Per-invocation args/flags win when given (":JSON pretty 4"); otherwise
--- fall back to the resolved config.<fmt>.indent/sep -- before these were
--- read here, the config values were merged/typed but never actually read
--- anywhere, so a user-set json.indent silently had no effect.
---@param fmt string
---@param opts Data.RenderOpts|nil
---@return Data.RenderOpts
local function resolve_render_opts(fmt, opts)
  opts = opts or {}
  local defaults = config.get(fmt) or {}
  return {
    indent = resolve_indent(opts.indent, defaults.indent),
    sep = opt_or_default(opts.sep, defaults.sep),
  }
end

---@class Data.Prepared
---@field formatter table
---@field opts Data.RenderOpts
---@field bufnr integer
---@field source Data.Source
---@field sink Data.Sink
---@field value any  # the decoded document (nil when decoding was skipped)

---@internal
--- Whether delivering the result would overwrite the input.
---@param p Data.Prepared
---@return boolean
local function replaces_source(p)
  return p.sink.kind == "inplace" or (p.sink.kind == "register" and p.sink.reg == p.source.reg)
end

---@internal
--- Gate for a JSON text the decoder reads with a loss (a key that comes twice, a
--- number JSON does not allow, text behind a NUL character). A target that
--- replaces the source is refused; any other target gets the result, and is told so.
---@param p Data.Prepared
---@param problem Data.JsonProblem
---@param prefix string
---@return boolean proceed
local function problem_may_go(p, problem, prefix)
  local from_buffer = p.source.kind == "buffer"
  local what = json_numbers.describe(problem, from_buffer and p.source.s0 or 0)
  if not from_buffer then
    what = ("register '%s', %s"):format(p.source.reg, what)
  end
  if replaces_source(p) then
    notify.error(prefix .. what .. " -- nothing written; use --split or --out-reg for a copy")
    return false
  end
  notify.warn(prefix .. what)
  return true
end

---@internal
--- The prelude `run`, `convert` and `filter` share: look the formatter up,
--- resolve the render options, resolve source/sink for the current buffer and
--- decode the input. Reports and returns nil on any failure.
---@param fmt string                # format of the INPUT
---@param cmd Lib.UserCommand.Args
---@param opts Data.RenderOpts|nil
---@param flags Data.IOFlags|nil
---@param o? { render_fmt?: string, decode?: boolean }  # `render_fmt`: format whose config supplies indent/sep (default `fmt`); `decode = false` skips decoding (ndjson)
---@return Data.Prepared|nil
local function prepare(fmt, cmd, opts, flags, o)
  o = o or {}
  local formatter = formats.get(fmt)
  if not formatter then
    notify.error(("unknown format '%s'"):format(tostring(fmt)))
    return nil
  end

  opts = resolve_render_opts(o.render_fmt or fmt, opts)

  local bufnr = vim.api.nvim_get_current_buf()
  local source, sink = resolve_io(bufnr, cmd, fmt, flags)
  if not source then
    return nil
  end
  ---@cast sink Data.Sink

  local value, notes
  if o.decode ~= false then
    local derr
    value, derr, notes = safe_call(formatter.decode, strip_bom(table.concat(source.lines, "\n")))
    if derr then
      notify.error(("%s decode failed: %s"):format(fmt:upper(), derr))
      return nil
    end
    -- The YAML decoder returns an empty table only when it found no data at all: blank lines,
    -- comments, or keys without a value. Writing that back would delete the scope.
    if fmt == "yaml" and type(value) == "table" and next(value) == nil then
      notify.error("YAML decode failed: no data (only blank lines, comments or empty values)")
      return nil
    end
    opts.spelled = notes and notes.spelled
  end

  ---@type Data.Prepared
  local p = {
    formatter = formatter,
    opts = opts,
    bufnr = bufnr,
    source = source,
    sink = sink,
    value = value,
  }
  if notes and notes.problem and not problem_may_go(p, notes.problem, fmt:upper() .. ": ") then
    return nil
  end
  return p
end

---@internal
--- Gate for an action that writes the decoded document back in its own format. Comments cannot be
--- written back, so a target that replaces the source is refused; any other target gets a copy
--- without them, and is told so.
---@param p Data.Prepared
---@param prefix string
---@return boolean proceed
local function comments_may_go(p, prefix)
  if not (p.formatter.has_comments and p.formatter.has_comments(p.value)) then
    return true
  end
  if replaces_source(p) then
    notify.error(
      prefix
        .. "the input has comments, which a rewrite would lose -- use --split or --out-reg for a copy without them"
    )
    return false
  end
  notify.warn(prefix .. "comments are not carried over into the result")
  p.opts.drop_comments = true
  return true
end

---@internal
--- Gate for a conversion to JSON: a flow collection or a tag is only text to the YAML decoder and
--- would arrive as a JSON string. A target that replaces the source is refused; any other target
--- gets the copy, and is told so.
---@param p Data.Prepared
---@param prefix string
---@return boolean proceed
local function opaque_may_go(p, prefix)
  local found = p.formatter.find_opaque
    and p.formatter.find_opaque(strip_bom(table.concat(p.source.lines, "\n")))
  if not found then
    return true
  end
  local what = ("line %d of the input holds a %s, which "):format(found.line, found.kind)
  if replaces_source(p) then
    notify.error(
      prefix
        .. what
        .. "would become a plain string -- write it in block style without tags, or use --split or --out-reg for a copy"
    )
    return false
  end
  notify.warn(prefix .. what .. "is a plain string in the result")
  return true
end

---@internal
--- Gate for a rewrite of XML with an entity reference the decoder cannot resolve (`&nbsp;`, or one
--- a DOCTYPE defines): it would come back as `&amp;nbsp;`. A target that replaces the source is
--- refused; any other target gets the result, and is told so.
---@param p Data.Prepared
---@param prefix string
---@return boolean proceed
local function references_may_go(p, prefix)
  local found = p.formatter.find_unresolved and p.formatter.find_unresolved(p.value)
  if not found then
    return true
  end
  local offset = p.source.kind == "buffer" and p.source.s0 or 0
  local what = ("line %d: %s cannot be resolved and would be written as &amp;%s"):format(
    found.line + offset,
    found.reference,
    found.reference:sub(2)
  )
  if replaces_source(p) then
    notify.error(prefix .. what .. " -- nothing written; use --split or --out-reg for a copy")
    return false
  end
  notify.warn(prefix .. what)
  return true
end

---@internal
--- A bare `00123` in YAML reads as a number and would reach JSON as `123`: what starts with a zero
--- and another digit is a code or an id, so it stays the text it was.
---@param value any # a decoded YAML document, changed in place
local function keep_leading_zeros(value)
  if type(value) ~= "table" then
    return
  end
  local meta = getmetatable(value)
  local raws = meta and meta.__yaml_raw
  for k, v in pairs(value) do
    local raw = raws and raws[k]
    if type(v) == "number" and raw and raw.text:find("^[-+]?0%d") then
      value[k] = raw.text
    else
      keep_leading_zeros(v)
    end
  end
end

--- Format the resolved input -- the buffer scope (range, fenced block, or
--- whole buffer) or a register (`--reg`) -- and deliver the result to the
--- resolved target (in place, a scratch split, or a register).
---@param fmt string              # "json"|"yaml"|"xml"
---@param mode Data.RenderMode
---@param cmd Lib.UserCommand.Args # the raw nvim user-command args (range info)
---@param opts? Data.RenderOpts    # per-invocation override; falls back to config.<fmt>.indent/sep when a field is nil
---@param flags? Data.IOFlags      # --reg / --inplace / --split / --out-reg
---@return nil
function M.run(fmt, mode, cmd, opts, flags)
  local p = prepare(fmt, cmd, opts, flags, { decode = mode ~= "ndjson" })
  if not p then
    return
  end

  if mode == "ndjson" then
    local first_line = p.source.kind == "buffer" and p.source.s0 + 1 or 1
    local out = run_ndjson(p.formatter, fmt, p.source.lines, p.opts, first_line)
    deliver(p.sink, p.source, out, fmt, mode)
    return
  end

  if
    (mode == "pretty" or mode == "sort" or mode == "compact")
    and not comments_may_go(p, fmt:upper() .. ": ")
  then
    return
  end

  if mode ~= "lines" and mode ~= "keys" and not references_may_go(p, fmt:upper() .. ": ") then
    return
  end

  local out, rerr = safe_call(p.formatter.render, p.value, mode, p.opts)
  if not out then
    notify.error(("%s render failed: %s"):format(fmt:upper(), rerr))
    return
  end
  deliver(p.sink, p.source, out, fmt, mode)
end

--- Convert the resolved scope from `src_fmt` to `dst_fmt`, replacing it with
--- the pretty-printed result in the target format (`:JSON to yaml`,
--- `:YAML to json`). XML is deliberately not wired into this: its decoded
--- element tree has no unambiguous mapping to or from a plain JSON/YAML
--- value without a schema -- see docs/architecture.md.
---@param src_fmt string
---@param dst_fmt string
---@param cmd Lib.UserCommand.Args
---@param opts? Data.RenderOpts
---@param flags? Data.IOFlags
---@return nil
function M.convert(src_fmt, dst_fmt, cmd, opts, flags)
  local src_formatter = formats.get(src_fmt)
  local dst_formatter = formats.get(dst_fmt)
  if not (src_formatter and dst_formatter) then
    notify.error(("unknown format '%s'"):format(tostring(not src_formatter and src_fmt or dst_fmt)))
    return
  end

  local p = prepare(src_fmt, cmd, opts, flags, { render_fmt = dst_fmt })
  if not p then
    return
  end

  if dst_fmt == "json" and not opaque_may_go(p, "YAML -> JSON: ") then
    return
  end

  if src_fmt == "yaml" and dst_fmt == "json" then
    keep_leading_zeros(p.value)
  end

  local restore
  if src_fmt == "json" and dst_fmt == "yaml" then
    p.opts.spelled = json_numbers.for_yaml(p.value, p.opts.spelled)
    p.value, restore = require("data.util.flow_empties").prepare(p.value)
  end

  local out, rerr = safe_call(dst_formatter.render, p.value, "pretty", p.opts)
  if not out then
    notify.error(("%s -> %s conversion failed: %s"):format(src_fmt:upper(), dst_fmt:upper(), rerr))
    return
  end

  if restore then
    out = restore(out)
  end

  if p.formatter.has_comments and p.formatter.has_comments(p.value) then
    notify.warn(
      ("%s -> %s: comments are not carried over"):format(src_fmt:upper(), dst_fmt:upper())
    )
  end

  -- The result is a `dst_fmt` document, so that is what a `--split`
  -- result buffer's 'filetype' has to say -- not the format it was read from.
  deliver(p.sink, p.source, out, dst_fmt, "pretty")
end

---@internal
--- Re-read `source.s0`/`source.e0` from the extmark tracking its scope
--- across the interactive prompt. `nvim_buf_get_extmark_by_id` returns an
--- empty list (not an error) when `mark_id` no longer resolves to a mark --
--- e.g. a foreign `nvim_buf_clear_namespace` call wiping it out from under
--- an otherwise-still-valid buffer -- and `mark[1]` is then nil, which a
--- caller must not hand to `nvim_buf_get_lines`/`nvim_buf_set_lines`
--- unchecked.
---@param bufnr integer
---@param mark_id integer
---@param source Data.Source
---@return boolean ok # false when the mark itself is gone; source is untouched
local function refresh_source_from_mark(bufnr, mark_id, source)
  local mark = vim.api.nvim_buf_get_extmark_by_id(bufnr, FILTER_NS, mark_id, { details = true })
  if mark[1] == nil then
    return false
  end
  source.s0 = mark[1]
  source.e0 = (mark[3] and mark[3].end_row) and (mark[3].end_row - 1) or source.e0
  return true
end

---@class Data.FilterCtx
---@field fmt string
---@field bufnr integer
---@field source Data.Source
---@field sink Data.Sink
---@field prefix string
---@field preview boolean
---@field tree boolean          # `--tree`: the result is a document, not `path: value` lines
---@field mark_id integer|nil   # extmark tracking the scope (in-place targets only)
---@field snapshot string[]|nil # the scope's text when the mark was set (in-place targets only)
---@field del_mark fun()

---@internal
--- Stage "track": for an in-place target, follow the scope with an extmark
--- across the prompt; other targets write somewhere that did not exist yet.
---@param bufnr integer
---@param source Data.Source
---@param sink Data.Sink
---@return integer|nil mark_id
---@return fun() del_mark
local function track_scope(bufnr, source, sink)
  if sink.kind ~= "inplace" then
    return nil, function() end
  end
  local mark_id = vim.api.nvim_buf_set_extmark(bufnr, FILTER_NS, source.s0, 0, {
    end_row = (source.e0 or 0) + 1,
    end_col = 0,
  })
  return mark_id,
    function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        pcall(vim.api.nvim_buf_del_extmark, bufnr, FILTER_NS, mark_id)
      end
    end
end

---@internal
--- Stage "re-read": the live scope text, after the prompt/preview gap. Reports
--- and returns nil when the buffer or the tracking mark is gone (the mark is
--- left for the caller's cleanup exactly as before: nothing is written).
---@param ctx Data.FilterCtx
---@param closed_when string  # "before the filter finished" / "during the preview"
---@return string[]|nil live
local function reread_scope(ctx, closed_when)
  if not vim.api.nvim_buf_is_valid(ctx.bufnr) then
    notify.error(
      ctx.prefix .. ("buffer was closed %s -- discarding the result"):format(closed_when)
    )
    return nil
  end
  if not refresh_source_from_mark(ctx.bufnr, ctx.mark_id, ctx.source) then
    notify.error(ctx.prefix .. "the scope's tracking mark is gone -- discarding the result")
    return nil
  end
  -- Deleting the scope's lines leaves an empty span, and writing to one inserts: the deleted
  -- text would come back.
  if ctx.source.e0 == ctx.source.s0 - 1 then
    notify.error(
      ctx.prefix .. ("the scope was deleted %s -- discarding the result"):format(closed_when)
    )
    return nil
  end
  return vim.api.nvim_buf_get_lines(ctx.bufnr, ctx.source.s0, (ctx.source.e0 or 0) + 1, false)
end

---@internal
--- Whether the scope's TEXT changed although its place did not: a
--- character-level edit inside it (nvim_buf_set_text, :s///) leaves
--- start/end untouched. A line-wise rewrite of the exact span already
--- inverts the extmark (`s0 > e0`) and fails loudly of its own accord in the
--- sink, with a clearer diagnosis than this check could give, so an inverted
--- span is not re-flagged here.
---@param source Data.Source
---@param live string[]
---@param expected string[]
---@return boolean
local function scope_drifted(source, live, expected)
  return source.s0 <= (source.e0 or -1) and not vim.deep_equal(live, expected)
end

---@internal
--- Stage "preview answer": the diff dialog was answered. The prompt is
--- another arbitrarily long gap, so the span is re-read from the extmark once
--- more rather than trusting the one taken before the preview opened, and
--- `out` -- computed from `before`, the snapshot the user actually reviewed --
--- must not replace text that changed after it was taken.
---@param ctx Data.FilterCtx
---@param out string[]
---@param before string[]
---@param apply boolean|nil
---@param problem Data.Problem|nil
local function on_preview_answer(ctx, out, before, apply, problem)
  if problem then
    report(problem, ctx.prefix)
    ctx.del_mark()
    return
  end
  if not apply then
    notify.info(ctx.prefix .. "discarded -- scope left unchanged")
    ctx.del_mark()
    return
  end

  if ctx.mark_id then
    local live = reread_scope(ctx, "during the preview")
    if not live then
      return
    end
    if scope_drifted(ctx.source, live, before) then
      notify.error(
        ctx.prefix .. "the scope changed while the preview dialog was open -- discarding the result"
      )
      ctx.del_mark()
      return
    end
  end
  ctx.del_mark()

  deliver(ctx.sink, ctx.source, out, ctx.fmt, ctx.tree and "pretty" or "filter", ctx.prefix)
end

---@internal
--- Stage "deliver": the clause loop produced `out`. Re-read the live scope
--- BEFORE anything else (the extmark has tracked it across the whole prompt,
--- and both the write span and the preview's "before" side have to come from
--- where the scope actually is now), then write directly or ask via the diff
--- preview first.
---@param ctx Data.FilterCtx
---@param out string[]|nil
---@param ferr string|nil
local function on_filtered(ctx, out, ferr)
  if ferr then
    notify.error(ctx.prefix .. ferr)
    ctx.del_mark()
    return
  end
  if not out then
    -- Cancelled before any clause was added -- nothing to do, silently.
    ctx.del_mark()
    return
  end
  if #out == 0 then
    notify.warn(ctx.prefix .. "no entries matched -- nothing written")
    ctx.del_mark()
    return
  end

  local before = ctx.source.lines
  if ctx.mark_id then
    local live = reread_scope(ctx, "before the filter finished")
    if not live then
      return
    end
    before = live
    -- `--preview` already shows the freshly re-read content for the user to
    -- judge before anything is written, so there is nothing silent to guard
    -- against there.
    -- Compared with the buffer's own text from before the prompt, not with `source.lines`: for
    -- `--reg --inplace` those are the register's lines, which the scope never matched.
    if not ctx.preview and scope_drifted(ctx.source, before, ctx.snapshot) then
      notify.error(
        ctx.prefix .. "the scope changed while the prompt was open -- discarding the result"
      )
      ctx.del_mark()
      return
    end
  end

  if not ctx.preview or vim.deep_equal(before, out) then
    -- Identical sides have nothing to show and nothing to decide: diff.nvim
    -- would report "No differences found" and open no window, leaving a
    -- prompt with no preview behind it.
    ctx.del_mark()
    deliver(ctx.sink, ctx.source, out, ctx.fmt, ctx.tree and "pretty" or "filter", ctx.prefix)
    return
  end

  require("data.preview").confirm({
    before = before,
    after = out,
    label = ("%s filter"):format(ctx.fmt),
    prompt = ("%s filter: replace %d line(s) with %d?"):format(ctx.fmt:upper(), #before, #out),
  }, function(apply, problem)
    on_preview_answer(ctx, out, before, apply, problem)
  end)
end

--- Interactively filter the resolved input down to the flattened path/value
--- entries matching a user-built `pickers.refine` clause stack (`:JSON
--- filter`/`:YAML filter`/`:XML filter`), then deliver the survivors'
--- `lines`-style text to the resolved target. See `data.filter` for the
--- actual clause loop; this only resolves source/target and decode, same
--- shape as `run`/`convert`, except the write happens later, from
--- `data.filter`'s `on_done` callback, once the interactive part is over.
---
--- That gap is exactly why an in-place target here cannot reuse
--- `run`/`convert`'s plain `s0`/`e0` line pair unchanged: the clause-building
--- prompt can take an arbitrary amount of time (however long a person takes
--- to pick fields and type terms), and nothing stops the buffer from being
--- edited elsewhere, made unmodifiable, or closed outright in that window --
--- a plain line pair captured before the prompt opened would then either
--- write over the wrong lines or throw a raw "invalid buffer" error out of
--- an async callback. An extmark tracks the scope's actual position across
--- whatever happens meanwhile (shrinking/growing with edits inside it the
--- same way any other extmark does), and buffer validity/`modifiable` are
--- checked again right before the write (in `data.scope.sink`), not just
--- once up front. A `--split`/`--out-reg` target needs none of that: it
--- writes somewhere that did not exist yet when the prompt opened.
---
--- `--preview` (or `preview.filter = true`) adds a second such gap: the
--- result is shown as a diff.nvim before/after diff and only written once
--- the user says so -- see `data.preview`. The extmark therefore stays alive
--- until after that decision, and the live span is re-read from it on both
--- sides of the preview.
---
--- Stages: `prepare` (resolve + decode) -> `track_scope` -> the clause loop
--- (`data.filter`) -> `on_filtered` (re-read, drift check, preview) ->
--- `on_preview_answer` (re-read, drift check) -> `deliver`.
---@param fmt string              # "json"|"yaml"|"xml"
---@param cmd Lib.UserCommand.Args
---@param opts? Data.RenderOpts
---@param flags? Data.IOFlags
---@return nil
function M.filter(fmt, cmd, opts, flags)
  local prefix = ("%s filter: "):format(fmt:upper())
  local tree = type(opts) == "table" and opts.tree == true
  if tree and fmt == "xml" then
    -- No unambiguous object model to rebuild a document from (docs/architecture.md).
    notify.error(prefix .. "--tree is not available for XML")
    return
  end
  local p = prepare(fmt, cmd, opts, flags)
  if not p then
    return
  end

  local preview, pproblem = preview_wanted(flags or {})
  if preview == nil then
    report(pproblem, prefix)
    return
  end
  if preview and p.sink.kind ~= "inplace" then
    -- Nothing to preview against: `--split`/`--out-reg` leave the scope
    -- exactly where it is, so the "before" is still on screen afterwards.
    notify.warn(prefix .. "--preview only applies to an in-place result -- ignored")
    preview = false
  end

  -- Asked before the clause prompt opens, not after the user has built a filter.
  if tree and not comments_may_go(p, prefix) then
    return
  end

  local mark_id, del_mark = track_scope(p.bufnr, p.source, p.sink)
  local snapshot = mark_id
    and vim.api.nvim_buf_get_lines(p.bufnr, p.source.s0, (p.source.e0 or 0) + 1, false)
  ---@type Data.FilterCtx
  local ctx = {
    fmt = fmt,
    bufnr = p.bufnr,
    source = p.source,
    sink = p.sink,
    prefix = prefix,
    preview = preview,
    tree = tree,
    mark_id = mark_id,
    snapshot = snapshot,
    del_mark = del_mark,
  }

  require("data.filter").run(p.formatter, p.value, p.opts, function(out, ferr)
    on_filtered(ctx, out, ferr)
  end, { tree = tree })
end

--- `:JSON infer` / `:YAML infer`: derive a JSON Schema (draft-07) from the resolved input and show it
--- as JSON. Never replaces the input: the default target is a scratch split (`--split`), `--out-reg`
--- sends it to a register, `--inplace` is refused. See `data.infer` for the rules.
---@param fmt string              # "json"|"yaml"
---@param cmd Lib.UserCommand.Args
---@param opts? Data.RenderOpts
---@param flags? Data.IOFlags
---@return nil
function M.infer(fmt, cmd, opts, flags)
  local prefix = ("%s infer: "):format(fmt:upper())
  if fmt == "xml" then
    notify.error(prefix .. "not available for XML (no object model)")
    return
  end
  flags = vim.deepcopy(flags or {})
  if flags.inplace then
    notify.error(prefix .. "never replaces the input -- use --split or --out-reg")
    return
  end
  if not flags.out_reg then
    flags.split = true
  end
  local p = prepare(fmt, cmd, opts, flags)
  if not p then
    return
  end
  local json = assert(formats.get("json"), "the json formatter is built in")
  local schema = require("data.infer").schema(p.value)
  local out, rerr = safe_call(json.render, schema, "pretty", p.opts)
  if not out then
    notify.error(prefix .. tostring(rerr))
    return
  end
  deliver(p.sink, p.source, out, "json", "infer", prefix)
end

---@internal
--- The formats `:Data` can fall back to when detection finds none, in the
--- order the picker lists them.
local ASK_FORMATS = { "json", "yaml", "xml" }

---@internal
--- Ask which format the input is. `on_choice(fmt)` fires only for a real
--- pick; a dismissed picker calls nothing. lib.nvim's kit chooser when it
--- loads (it defers to a user's `vim.ui.select` override itself), plain
--- `vim.ui.select` otherwise.
---@param prompt string
---@param on_choice fun(fmt: string)
---@return nil
local function ask_format(prompt, on_choice)
  local function format_item(fmt)
    return fmt:upper()
  end
  local ok, kit = pcall(require, "lib.nvim.ui.kit")
  if ok and type(kit) == "table" and type(kit.select) == "function" then
    kit.select({
      items = ASK_FORMATS,
      title = prompt,
      format_item = format_item,
      respect_override = true,
      on_select = function(fmt)
        on_choice(fmt)
      end,
    })
    return
  end
  vim.ui.select(ASK_FORMATS, { prompt = prompt, format_item = format_item }, function(fmt)
    if fmt ~= nil then
      on_choice(fmt)
    end
  end)
end

--- Auto-detect the format for a `:Data <action>` invocation (an enclosing
--- fenced code block's language when the cursor sits inside one and no
--- explicit range was given, the register's own first non-blank line under
--- `--reg`, otherwise the buffer's own filetype -- see `data.detect`) and
--- dispatch to `run`/`filter` accordingly. When none of those names a
--- format, it asks for JSON/YAML/XML and goes on with the same input; a
--- dismissed question does nothing. `:JSON`/`:YAML`/`:XML` never need this:
--- the verb itself already says the format.
---@param action string # "pretty"|"lines"|"keys"|"sort"|"filter" -- the format-agnostic subset every formatter supports the same way
---@param cmd Lib.UserCommand.Args
---@param opts? Data.RenderOpts
---@param flags? Data.IOFlags
---@return nil
function M.run_auto(action, cmd, opts, flags)
  local bufnr = vim.api.nvim_get_current_buf()
  -- A register named here is read twice: once for the format sniff, once
  -- for the source itself further down. Reading a register has no side
  -- effects and no cost worth threading a pre-resolved source through two
  -- public functions to avoid.
  local fmt, derr, undetermined = require("data.detect").format(bufnr, cmd, flags)

  local function dispatch(chosen)
    if action == "filter" then
      M.filter(chosen, cmd, opts, flags)
    else
      M.run(chosen, action, cmd, opts, flags)
    end
  end

  if fmt then
    dispatch(fmt)
    return
  end
  if not undetermined then
    notify.error(derr)
    return
  end

  -- The input was read but names no format (UI-05): ask for it instead of
  -- telling the user to retype the command as :JSON/:YAML/:XML. The same
  -- `cmd` and `flags` go on, so the same range, scope or register is used.
  -- A dismissed picker does nothing further.
  ask_format(("[data] %s -- which format is it?"):format(derr), function(chosen)
    -- `M.run`/`M.filter` act on the current buffer; the picker is async, so
    -- make sure that is still the buffer the question was about.
    if vim.api.nvim_get_current_buf() ~= bufnr then
      notify.error("the current buffer changed while the format was asked -- nothing done")
      return
    end
    dispatch(chosen)
  end)
end

--- Configure data.nvim and wire up its user commands.
---@param opts? DataConfig
---@return nil
function M.setup(opts)
  config.setup(opts)
  require("data.bindings").setup()
end

return M
