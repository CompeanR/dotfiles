-- pi popup for code questions.
--
-- Global:
-- <leader>pa  ask pi about a selection or the code around the cursor
-- <leader>pd  explain the focused diagnostic under cursor (or in visual selection)
-- <leader>pe  explain a selection or the code around the cursor
-- <leader>pp  open/toggle the popup;  <C-q> or <C-g> hides it from inside
--             <C-s> docks the popup to a right split (press again to float)
--
-- The hunk is written to a temp file and passed as a pi `@file` argument, so the
-- prompt itself stays a single line. That matters: it lets a second question be
-- typed into an already-running pi TUI instead of spawning a new one.

local M = {}

local scratch_dir = vim.fn.stdpath("cache") .. "/pi-diffview"

-- Keep the lightweight popup independent from the global pi defaults. The model
-- must match an entry in ~/dotfiles/pi/settings.json "enabledModels".
local MODEL = "anthropic/claude-opus-5-5"
local THINKING = "medium"

-- pi is not detected by screen scraping — it registers itself through the
-- herdr-agent-state / herdr-attention extensions, which both enable themselves
-- only when HERDR_ENV == "1" (with HERDR_SOCKET_PATH and HERDR_PANE_ID set).
-- Clearing that one variable in the popup's environment keeps this transient
-- session out of the sidebar entirely, and silences its attention toasts, while
-- leaving real pi sessions in their own panes untouched.
local NO_HERDR_AGENT = { HERDR_ENV = "0" }

-- A terminal window only follows its cursor while it has focus. Keep the pi
-- split at the live end of its buffer even when the editor owns the cursor,
-- but leave the current terminal window alone so <C-d>/<C-u> can scroll it.
local terminal_scrollers = {}

---@param buf integer
local function scroll_terminal_to_bottom(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local last = vim.api.nvim_buf_line_count(buf)
  if last < 1 then return end

  local current = vim.api.nvim_get_current_win()
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if win ~= current and vim.api.nvim_win_is_valid(win) then pcall(vim.api.nvim_win_set_cursor, win, { last, 0 }) end
  end
end

---@param buf integer
local function attach_terminal_scroll(buf)
  if terminal_scrollers[buf] then
    terminal_scrollers[buf]()
    return
  end

  local pending = false
  local function schedule_scroll()
    if pending then return end
    pending = true
    vim.schedule(function()
      pending = false
      if not vim.api.nvim_buf_is_valid(buf) then
        terminal_scrollers[buf] = nil
        return
      end
      scroll_terminal_to_bottom(buf)
    end)
  end

  terminal_scrollers[buf] = schedule_scroll
  vim.api.nvim_buf_attach(buf, false, {
    on_lines = schedule_scroll,
    on_detach = function() terminal_scrollers[buf] = nil end,
  })
  schedule_scroll()
end

---Lines of the current visual selection, or nil when not in visual mode.
---@return integer?, integer?
local function visual_range()
  local mode = vim.fn.mode()
  if not mode:match("^[vV\22]") then return nil end
  -- Leave visual mode so '< and '> are set.
  vim.cmd("normal! \27")
  local s = vim.fn.line("'<")
  local e = vim.fn.line("'>")
  if s > e then
    s, e = e, s
  end
  return s, e
end

---Extent of the diff-highlighted block under the cursor in the current window.
---Falls back to a window around the cursor when sitting on a context line.
---@return integer, integer
local function hunk_range()
  local lnum = vim.fn.line(".")
  local last = vim.fn.line("$")

  -- diff_hlID is window-local and returns 0 for unchanged lines.
  local function changed(l) return vim.fn.diff_hlID(l, 1) ~= 0 end

  if not changed(lnum) then return math.max(1, lnum - 15), math.min(last, lnum + 15) end

  local s, e = lnum, lnum
  while s > 1 and changed(s - 1) do
    s = s - 1
  end
  while e < last and changed(e + 1) do
    e = e + 1
  end
  -- A little context on each side makes the excerpt readable on its own.
  return math.max(1, s - 5), math.min(last, e + 5)
end

---Describe what is being reviewed, for the prompt header.
local function review_context()
  local branch = vim.fn.systemlist("git rev-parse --abbrev-ref HEAD")[1]
  if vim.v.shell_error ~= 0 then branch = nil end
  local parts = {}
  if branch then parts[#parts + 1] = "branch: " .. branch end
  local review = package.loaded["config.review_mode"]
  if review and review.is_active() and review.base() then parts[#parts + 1] = "review base: " .. review.base() end
  return table.concat(parts, ", ")
end

local function repo_relative_path(name)
  local normalized = vim.fs.normalize(name)
  local root = vim.fs.root(normalized, ".git")
  if root then
    root = vim.fs.normalize(root)
    if normalized:sub(1, #root + 1) == root .. "/" then return normalized:sub(#root + 2) end
  end
  return vim.fn.fnamemodify(name, ":.")
end

local pid = vim.uv.os_getpid()
local excerpt_seq = 0

---@param lines string[]
---@return string?
local function write_excerpt(lines)
  vim.fn.mkdir(scratch_dir, "p")
  excerpt_seq = excerpt_seq + 1
  -- pid-scoped: the cache dir is shared by every nvim instance, and one
  -- instance's exit cleanup must not delete a file another just handed to pi.
  local file = ("%s/excerpt-%d-%d.md"):format(scratch_dir, pid, excerpt_seq)
  if vim.fn.writefile(lines, file) ~= 0 then
    vim.notify("[pi-diffview] could not write " .. file, vim.log.levels.ERROR)
    return nil
  end
  return file
end

---Write the excerpt to a temp file and return its path.
---@return string?
local function capture()
  local buf = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(buf)

  local side = vim.wo.diff and "WORKING (right pane)" or "WORKING"
  local path = vim.fn.fnamemodify(name, ":.")

  local s, e = visual_range()
  if not s then
    local gs = package.loaded.gitsigns
    local ok, hunks = pcall(function() return gs and gs.get_hunks and gs.get_hunks(buf) or {} end)
    if ok and hunks and #hunks > 0 then
      local hunk = require("config.git_hunk_nav").hunk_at(hunks, vim.api.nvim_win_get_cursor(0)[1])
      if hunk and type(hunk.head) == "string" and type(hunk.lines) == "table" then
        local header = {
          ("File: %s"):format(repo_relative_path(name)),
          ("Hunk: %s"):format(hunk.head),
        }
        local review = package.loaded["config.review_mode"]
        if review and review.is_active() and review.base() then header[#header + 1] = "review base: " .. review.base() end
        header[#header + 1] = ""
        header[#header + 1] = "```diff"
        vim.list_extend(header, hunk.lines)
        header[#header + 1] = "```"
        return write_excerpt(header)
      end
    end
    s, e = hunk_range()
  end

  local lines = vim.api.nvim_buf_get_lines(buf, s - 1, e, false)
  if #lines == 0 then return nil end

  local header = {
    ("File: %s"):format(path ~= "" and path or "(unnamed)"),
    ("Lines: %d-%d  [%s]"):format(s, e, side),
  }
  local ctx = review_context()
  if ctx ~= "" then header[#header + 1] = ctx end
  header[#header + 1] = ""
  header[#header + 1] = ("```%s"):format(vim.bo[buf].filetype or "")
  vim.list_extend(header, lines)
  header[#header + 1] = "```"

  return write_excerpt(header)
end

local function diagnostic_end_lnum(d)
  local d_end = d.end_lnum or d.lnum
  if d_end > d.lnum and d.end_col == 0 then return d_end - 1 end
  return d_end
end

local function diagnostics_in_range(diags, start_lnum0, end_lnum0)
  local matched = {}
  for _, d in ipairs(diags) do
    local d_end = diagnostic_end_lnum(d)
    if d.lnum <= end_lnum0 and d_end >= start_lnum0 then matched[#matched + 1] = d end
  end
  return matched
end

local function cursor_contains_diagnostic(d, lnum0, col, line_len)
  local d_lnum = d.lnum
  local d_col = d.col or 0
  local d_end_lnum = d.end_lnum or d_lnum
  local d_end_col = d.end_col or d_col
  local max_col = math.max(0, line_len - 1)

  if d_lnum == d_end_lnum and d_col == d_end_col then
    return lnum0 == d_lnum and col == math.min(d_col, max_col)
  end
  if lnum0 < d_lnum or lnum0 > d_end_lnum then return false end
  if lnum0 == d_lnum and col < math.min(d_col, max_col) then return false end
  if lnum0 == d_end_lnum and col >= d_end_col then return false end
  return true
end

local function diagnostic_col_distance(d, lnum0, col)
  local d_lnum = d.lnum
  local d_end_lnum = diagnostic_end_lnum(d)
  local start_c = d.col or 0
  local end_c = d.end_col and math.max(0, d.end_col - 1) or start_c

  if d_lnum == lnum0 and d_end_lnum == lnum0 then
    if col < start_c then return start_c - col end
    if col > end_c then return col - end_c end
    return 0
  end
  if d_lnum == lnum0 then return col < start_c and (start_c - col) or 0 end
  if d_end_lnum == lnum0 then return col > end_c and (col - end_c) or 0 end
  return 0
end

local function diagnostic_span_size(d)
  local lines = diagnostic_end_lnum(d) - d.lnum
  local cols = math.max(0, (d.end_col or d.col or 0) - (d.col or 0))
  return lines, cols
end

local function focused_diagnostic(diags, lnum0, col, line_len)
  local at_cursor = {}
  for _, d in ipairs(diags) do
    if cursor_contains_diagnostic(d, lnum0, col, line_len) then at_cursor[#at_cursor + 1] = d end
  end

  if #at_cursor > 0 then
    local max_col = math.max(0, line_len - 1)
    table.sort(at_cursor, function(a, b)
      local a_exact = a.lnum == lnum0 and math.min(a.col or 0, max_col) == col
      local b_exact = b.lnum == lnum0 and math.min(b.col or 0, max_col) == col
      if a_exact ~= b_exact then return a_exact end
      local a_lines, a_cols = diagnostic_span_size(a)
      local b_lines, b_cols = diagnostic_span_size(b)
      if a_lines ~= b_lines then return a_lines < b_lines end
      if a_cols ~= b_cols then return a_cols < b_cols end
      return (a.severity or 99) < (b.severity or 99)
    end)
    return at_cursor[1]
  end

  local on_line = diagnostics_in_range(diags, lnum0, lnum0)
  if #on_line == 0 then return nil end

  table.sort(on_line, function(a, b)
    local a_dist = diagnostic_col_distance(a, lnum0, col)
    local b_dist = diagnostic_col_distance(b, lnum0, col)
    if a_dist ~= b_dist then return a_dist < b_dist end
    local a_lines, a_cols = diagnostic_span_size(a)
    local b_lines, b_cols = diagnostic_span_size(b)
    if a_lines ~= b_lines then return a_lines < b_lines end
    if a_cols ~= b_cols then return a_cols < b_cols end
    return (a.severity or 99) < (b.severity or 99)
  end)
  return on_line[1]
end

local function format_diagnostic(d)
  local sev = vim.diagnostic.severity[d.severity] or "DIAGNOSTIC"
  local s_line = d.lnum + 1
  local s_col = (d.col or 0) + 1
  local loc = ("%d:%d"):format(s_line, s_col)
  if d.end_lnum and d.end_lnum > d.lnum then loc = ("%s-%d"):format(loc, d.end_lnum + 1) end

  local origin = {}
  if d.source and d.source ~= "" then origin[#origin + 1] = d.source end
  if d.code ~= nil and tostring(d.code) ~= "" then origin[#origin + 1] = tostring(d.code) end
  local meta = #origin > 0 and (" (%s)"):format(table.concat(origin, " ")) or ""

  local msg_lines = vim.split(vim.trim(d.message or ""), "\n", { plain = true })
  local first = ("- [%s] line %s%s: %s"):format(sev, loc, meta, msg_lines[1] or "")
  if #msg_lines == 1 then return { first } end

  local out = { first }
  for i = 2, #msg_lines do
    out[#out + 1] = "  " .. msg_lines[i]
  end
  return out
end

local function merge_ranges(ranges)
  table.sort(ranges, function(a, b) return a[1] < b[1] end)
  local merged = {}
  for _, r in ipairs(ranges) do
    local last = merged[#merged]
    if last and r[1] <= last[2] + 1 then
      if r[2] > last[2] then last[2] = r[2] end
    else
      merged[#merged + 1] = { r[1], r[2] }
    end
  end
  return merged
end

---@return string?, integer?, string?
local function capture_diagnostics()
  local buf = vim.api.nvim_get_current_buf()
  local all = vim.diagnostic.get(buf)
  local s, e = visual_range()
  local diags, scope, pad

  if s then
    diags = diagnostics_in_range(all, s - 1, e - 1)
    if #diags == 0 then return nil, nil, "no diagnostics in selection" end
    scope = s == e and ("line %d"):format(s) or ("lines %d-%d"):format(s, e)
    pad = 5
  else
    local cursor = vim.api.nvim_win_get_cursor(0)
    local lnum0, col = cursor[1] - 1, cursor[2]
    local line = vim.api.nvim_buf_get_lines(buf, lnum0, lnum0 + 1, false)[1] or ""
    local focused = focused_diagnostic(all, lnum0, col, #line)
    if not focused then return nil, nil, "no diagnostic under cursor" end
    diags = { focused }
    scope = ("line %d:%d"):format(focused.lnum + 1, (focused.col or 0) + 1)
    pad = 15
  end

  table.sort(diags, function(a, b)
    if a.lnum ~= b.lnum then return a.lnum < b.lnum end
    if (a.col or 0) ~= (b.col or 0) then return (a.col or 0) < (b.col or 0) end
    return (a.severity or 99) < (b.severity or 99)
  end)

  local name = vim.api.nvim_buf_get_name(buf)
  local path = name ~= "" and repo_relative_path(name) or "(unnamed)"
  local out = {
    ("File: %s"):format(path),
    ("Scope: %s"):format(scope),
  }
  local ctx = review_context()
  if ctx ~= "" then out[#out + 1] = ctx end
  out[#out + 1] = ""
  out[#out + 1] = #diags == 1 and "Diagnostic:" or "Diagnostics:"
  for _, d in ipairs(diags) do
    vim.list_extend(out, format_diagnostic(d))
  end

  local total = vim.api.nvim_buf_line_count(buf)
  if total > 0 then
    local ranges = {}
    if s then ranges[#ranges + 1] = { math.max(1, s - pad), math.min(total, e + pad) } end
    for _, d in ipairs(diags) do
      local start_line = math.min(total, math.max(1, d.lnum + 1))
      local end_line = math.min(total, math.max(start_line, diagnostic_end_lnum(d) + 1))
      ranges[#ranges + 1] = { math.max(1, start_line - pad), math.min(total, end_line + pad) }
    end

    local ft = vim.bo[buf].filetype or ""
    for _, r in ipairs(merge_ranges(ranges)) do
      local lines = vim.api.nvim_buf_get_lines(buf, r[1] - 1, r[2], false)
      local width = #tostring(r[2])
      local fmt = "%" .. width .. "d | %s"
      out[#out + 1] = ""
      out[#out + 1] = ("Lines: %d-%d"):format(r[1], r[2])
      out[#out + 1] = ("```%s"):format(ft)
      for i, line in ipairs(lines) do
        out[#out + 1] = fmt:format(r[1] + i - 1, line)
      end
      out[#out + 1] = "```"
    end
  end

  return write_excerpt(out), #diags
end

---The running pi terminal, if any.
local function pi_term()
  local ok, terminal = pcall(require, "snacks.terminal")
  if not ok then return nil end
  for _, term in ipairs(terminal.list()) do
    if vim.api.nvim_buf_is_valid(term.buf) and vim.b[term.buf].pi_diffview then return term end
  end
  return nil
end

-- Snacks cannot retarget a live float into a split; hide+show keeps the same
-- terminal buffer (and the running pi job) and opens it in the other layout.
local FLOAT = { position = "float", width = 0.85, height = 0.95, border = "rounded" }
local SIDE = { position = "right", width = 0.4, height = 0, border = "none" }

local function toggle_side(win)
  local layout = win.opts.position == "right" and FLOAT or SIDE
  win:hide()
  win.opts.position = layout.position
  win.opts.width = layout.width
  win.opts.height = layout.height
  win.opts.border = layout.border
  win.opts.backdrop = layout.position == "float" and 60 or false
  win.opts.wo = win.opts.wo or {}
  win.opts.wo.winfixwidth = layout.position == "right"
  win.opts.wo.winbar = layout.position == "float" and "" or " pi — agent "
  win:show()
end

---Open a new pi popup, optionally with initial arguments.
---@param args? string[]
---@return snacks.terminal?
local function open_pi(args)
  local ok, terminal = pcall(require, "snacks.terminal")
  if not ok then
    vim.notify("[pi-diffview] snacks.terminal unavailable", vim.log.levels.ERROR)
    return nil
  end

  -- nice: pi is a Node process that will happily saturate a core. On a 2-CPU box
  -- that starves the editor; deprioritising it keeps typing responsive while the
  -- answer streams in (it costs pi some latency, not correctness).
  --
  -- -n names the pi session, so it is distinguishable in `pi --resume` too.
  local cmd = {
    "nice",
    "-n",
    "15",
    "pi",
    "--model",
    MODEL,
    "--thinking",
    THINKING,
    "-n",
    "nvim popup",
  }
  vim.list_extend(cmd, args or {})

  -- pi leaves plain text in the terminal's default foreground, which inside nvim
  -- is the colorscheme's Normal (gruvbox beige), not pi's matte-black theme text.
  vim.api.nvim_set_hl(0, "PiNormal", { fg = "#bebebe" })

  local term = terminal.open(cmd, {
    win = vim.tbl_extend("force", FLOAT, {
      wo = { winhighlight = "Normal:PiNormal,NormalNC:PiNormal,NormalFloat:PiNormal" },
      on_buf = function(self) attach_terminal_scroll(self.buf) end,
      on_win = function(self)
        local schedule_scroll = terminal_scrollers[self.buf]
        if schedule_scroll then schedule_scroll() end
      end,
      title = " pi — agent ",
      title_pos = "center",
      -- Must live under `win`: terminal.open passes only opts.win to Snacks.win,
      -- so keys declared at the top level are silently dropped.
      --
      -- Avoids herdr's bindings — alt+q is its close_pane, ctrl+h/k/l its pane
      -- navigation, alt+g its lazygit popup.
      keys = {
        pi_hide = {
          "<C-q>",
          function(self) self:hide() end,
          mode = { "t", "n" },
          desc = "Hide pi popup",
        },
        pi_hide_g = {
          "<C-g>",
          function(self) self:hide() end,
          mode = { "t", "n" },
          desc = "Hide pi popup",
        },
        pi_side = {
          "<C-s>",
          toggle_side,
          mode = { "t", "n" },
          desc = "Toggle pi right split",
        },
      },
    }),
    env = NO_HERDR_AGENT,
    interactive = true,
  })
  if term and term.buf then vim.b[term.buf].pi_diffview = true end
  return term
end

---Send an already-captured excerpt plus a question to pi, reusing the open
---session when there is one.
---@param file string path to the excerpt written by capture()
---@param question string
local function send(file, question)
  local existing = pi_term()
  if existing then
    existing:show()
    local job = vim.b[existing.buf].terminal_job_id
    if job then
      -- Into a running TUI the @file reference is parsed inline, so one line is
      -- right here — unlike argv, where it must be its own argument.
      vim.api.nvim_chan_send(job, ("@%s %s"):format(file, question) .. "\r")
      return
    end
  end

  -- `pi [@files...] [messages...]` — the @file must be a separate argv entry, or
  -- pi reads the whole string as one filename.
  open_pi({ "@" .. file, question })
end

function M.ask()
  -- Capture before vim.ui.input runs: the input popup ends visual mode, which
  -- would otherwise lose the selection the question is about.
  local file = capture()
  if not file then
    vim.notify("[pi-diffview] nothing under the cursor to send", vim.log.levels.WARN)
    return
  end
  vim.ui.input({ prompt = "Ask pi about this code: " }, function(answer)
    if answer and answer ~= "" then send(file, answer) end
  end)
end

---Open the popup, or hide/show it without losing the session.
function M.toggle()
  local term = pi_term()
  -- Deliberately buf_valid, not valid(): valid() also requires a live window, so
  -- a hidden-but-running session would look like no session at all.
  if term and term:buf_valid() then
    term:toggle()
    return
  end
  open_pi()
end

function M.explain()
  local file = capture()
  if not file then
    vim.notify("[pi-diffview] nothing under the cursor to send", vim.log.levels.WARN)
    return
  end
  send(file, "Explain this code clearly and concisely. If it is a diff, explain what changed and why.")
end

function M.diagnostics()
  local file, count, reason = capture_diagnostics()
  if not file then
    if reason then vim.notify("[pi-diffview] " .. reason, vim.log.levels.WARN) end
    return
  end
  local prompt = count == 1
      and "Explain this diagnostic clearly and concisely: why it is happening and how to fix it (do not edit files unless asked)."
    or "Explain these diagnostics clearly and concisely: why each one is happening and how to fix it (do not edit files unless asked)."
  send(file, prompt)
end

package.loaded["pi_diffview"] = M

-- Excerpts are only needed until pi has read them; clear this instance's own
-- files on exit (other instances may still be mid-question with theirs), plus
-- anything a crashed instance orphaned more than a day ago.
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    local day_ago = os.time() - 24 * 60 * 60
    local own_prefix = ("/excerpt-%d-"):format(pid)
    for _, f in ipairs(vim.fn.glob(scratch_dir .. "/excerpt-*.md", false, true)) do
      if f:find(own_prefix, 1, true) or vim.fn.getftime(f) < day_ago then pcall(vim.fn.delete, f) end
    end
  end,
})

-- Namespaced globally to preserve LazyVim's <leader>e explorer mapping.
vim.keymap.set({ "n", "x" }, "<leader>pa", M.ask, { desc = "pi: ask about this code" })
vim.keymap.set({ "n", "x" }, "<leader>pd", M.diagnostics, { desc = "pi: explain diagnostics" })
vim.keymap.set({ "n", "x" }, "<leader>pe", M.explain, { desc = "pi: explain this code" })
vim.keymap.set("n", "<leader>pp", M.toggle, { desc = "pi: open/toggle popup" })

return {}
