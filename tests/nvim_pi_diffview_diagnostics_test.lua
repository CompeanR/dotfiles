-- Runnable with: nvim --clean --headless -u NONE -l tests/nvim_pi_diffview_diagnostics_test.lua
local src = debug.getinfo(1, "S").source:sub(2)
local root = src:match("^(.*)/tests/") or "."
package.path = root .. "/nvim/lua/?.lua;" .. package.path

local opened = {}
local fake_terminal = {}
function fake_terminal.list() return {} end
function fake_terminal.open(cmd, _)
  opened[#opened + 1] = cmd
  return { buf = vim.api.nvim_create_buf(false, true) }
end

local notifications = {}
vim.notify = function(msg, level) notifications[#notifications + 1] = { msg = msg, level = level } end

package.loaded["snacks.terminal"] = fake_terminal
dofile(root .. "/nvim/lua/plugins/pi-diffview.lua")
local pi = assert(package.loaded.pi_diffview)

local failed = false
local function report(name, ok, detail)
  if ok then
    print("ok - " .. name)
  else
    failed = true
    print("not ok - " .. name .. (detail and (": " .. detail) or ""))
  end
end

local function last_excerpt()
  local cmd = opened[#opened]
  if not cmd then return nil, nil end
  local arg = cmd[#cmd - 1]
  local prompt = cmd[#cmd]
  local path = arg and arg:match("^@(.+)$")
  if not path then return nil, prompt end
  return table.concat(vim.fn.readfile(path), "\n"), prompt
end

local nmap = vim.fn.maparg("<leader>pd", "n", false, true)
local xmap = vim.fn.maparg("<leader>pd", "x", false, true)
report("<leader>pd mapped in normal mode", type(nmap) == "table" and nmap.desc == "pi: explain diagnostics")
report("<leader>pd mapped in visual mode", type(xmap) == "table" and xmap.desc == "pi: explain diagnostics")

vim.cmd("enew")
local buf = vim.api.nvim_get_current_buf()
vim.bo[buf].filetype = "lua"
local lines = {}
for i = 1, 40 do
  lines[i] = ("local v%d = foo(bar) + baz(qux)"):format(i)
end
vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

pi.diagnostics()
report("warns when buffer has no diagnostics", #opened == 0 and notifications[#notifications].msg:find("no diagnostic under cursor", 1, true) ~= nil)

local ns = vim.api.nvim_create_namespace("test_pi_diag")
vim.diagnostic.set(ns, buf, {
  -- Line 10 (0-indexed 9): outer expression + two inner diagnostics
  {
    lnum = 9,
    col = 12,
    end_lnum = 9,
    end_col = 31,
    severity = vim.diagnostic.severity.WARN,
    source = "lua_ls",
    code = "outer-expr",
    message = "Outer expression warning",
  },
  {
    lnum = 9,
    col = 12,
    end_lnum = 9,
    end_col = 15,
    severity = vim.diagnostic.severity.ERROR,
    source = "lua_ls",
    code = "undefined-foo",
    message = "Undefined global `foo`",
  },
  {
    lnum = 9,
    col = 23,
    end_lnum = 9,
    end_col = 26,
    severity = vim.diagnostic.severity.ERROR,
    source = "lua_ls",
    code = "undefined-baz",
    message = "Undefined global `baz`\nExpected a function.",
  },
  -- Line 20 (0-indexed 19): zero-width diagnostic + normal diagnostic on same line
  {
    lnum = 19,
    col = 6,
    severity = vim.diagnostic.severity.WARN,
    source = "lint",
    message = "Zero-width warning on v20",
  },
  {
    lnum = 19,
    col = 23,
    end_lnum = 19,
    end_col = 26,
    severity = vim.diagnostic.severity.ERROR,
    source = "lua_ls",
    message = "Error on baz at line 20",
  },
  -- Multi-line diagnostic spanning lines 30-31 (0-indexed 29..30, exclusive end_col=0 on line 32/index 31)
  {
    lnum = 29,
    col = 0,
    end_lnum = 31,
    end_col = 0,
    severity = vim.diagnostic.severity.ERROR,
    source = "ts",
    code = 2322,
    message = "Multi-line type mismatch",
  },
})

-- Clean line warns instead of dumping whole buffer
vim.api.nvim_win_set_cursor(0, { 1, 0 })
pi.diagnostics()
report("clean cursor line warns instead of dumping buffer", #opened == 0 and notifications[#notifications].msg:find("no diagnostic under cursor", 1, true) ~= nil)

-- Simulates [d / ]d jumping directly to baz at (10, 23): picks inner baz over enclosing outer-expr
vim.api.nvim_win_set_cursor(0, { 10, 23 })
pi.diagnostics()
local text, prompt = last_excerpt()
report("cursor on baz opens pi", #opened == 1 and text ~= nil)
report("picks only focused diagnostic baz", text:find("Undefined global `baz`", 1, true) ~= nil and text:find("Outer expression warning", 1, true) == nil and text:find("Undefined global `foo`", 1, true) == nil, text)
report("indents multi-line diagnostic message", text:find("  Expected a function.", 1, true) ~= nil, text)
report("uses singular prompt for focused diagnostic", prompt ~= nil and prompt:find("Explain this diagnostic", 1, true) ~= nil and not prompt:find("\n", 1, true), tostring(prompt))

-- Simulates [d jumping to foo at (10, 12): same start col as outer-expr, picks narrower inner foo
vim.api.nvim_win_set_cursor(0, { 10, 12 })
pi.diagnostics()
text = last_excerpt()
report("prefers narrower diagnostic at same start col", text:find("Undefined global `foo`", 1, true) ~= nil and text:find("Outer expression warning", 1, true) == nil, text)

-- Cursor on line 10 at col 0 (outside all spans): falls back to nearest diagnostic on line (col 12, foo over outer-expr)
vim.api.nvim_win_set_cursor(0, { 10, 0 })
pi.diagnostics()
text = last_excerpt()
report("off-column cursor on line falls back to nearest diagnostic", text:find("Undefined global `foo`", 1, true) ~= nil and text:find("Undefined global `baz`", 1, true) == nil, text)

-- Cursor at end of line 10: falls back to baz (col 23..26) vs outer (12..31 -> col 30 is inside outer)
vim.api.nvim_win_set_cursor(0, { 20, 23 })
pi.diagnostics()
text = last_excerpt()
report("zero-width diagnostic earlier on line does not swallow later diagnostic", text:find("Error on baz at line 20", 1, true) ~= nil and text:find("Zero-width warning on v20", 1, true) == nil, text)

vim.api.nvim_win_set_cursor(0, { 20, 6 })
pi.diagnostics()
text = last_excerpt()
report("zero-width diagnostic matches when cursor is on its exact col", text:find("Zero-width warning on v20", 1, true) ~= nil and text:find("Error on baz at line 20", 1, true) == nil, text)

-- Multi-line diagnostic with end_col=0 on line 32 should match line 31 but NOT line 32
vim.api.nvim_win_set_cursor(0, { 31, 4 })
pi.diagnostics()
text = last_excerpt()
report("multi-line diagnostic matches inside span", text:find("Multi-line type mismatch", 1, true) ~= nil, text)

local count_before_32 = #opened
vim.api.nvim_win_set_cursor(0, { 32, 0 })
pi.diagnostics()
report("multi-line diagnostic with end_col=0 does not match next line", #opened == count_before_32)

-- Visual mode across lines 10..20 captures all diagnostics in selection
vim.api.nvim_win_set_cursor(0, { 10, 0 })
vim.cmd("normal! V10j")
pi.diagnostics()
text, prompt = last_excerpt()
report("visual mode explains all diagnostics in selection", text:find("Scope: lines 10-20", 1, true) ~= nil and text:find("Undefined global `foo`", 1, true) ~= nil and text:find("Error on baz at line 20", 1, true) ~= nil and text:find("Multi-line type mismatch", 1, true) == nil, text)
report("visual mode uses plural prompt when multiple diagnostics", prompt ~= nil and prompt:find("Explain these diagnostics", 1, true) ~= nil, tostring(prompt))

local count_before_empty_vis = #opened
vim.api.nvim_win_set_cursor(0, { 1, 0 })
vim.cmd("normal! V3j")
pi.diagnostics()
report("visual selection with no diagnostics warns without opening pi", #opened == count_before_empty_vis and notifications[#notifications].msg:find("no diagnostics in selection", 1, true) ~= nil)

-- End-to-end [d jump (vim.diagnostic.jump) focuses each diagnostic one by one
vim.api.nvim_win_set_cursor(0, { 10, 30 })
vim.diagnostic.jump({ count = -1 })
pi.diagnostics()
text = last_excerpt()
report("[d jump to baz focuses only baz", text:find("Undefined global `baz`", 1, true) ~= nil and text:find("Undefined global `foo`", 1, true) == nil, text)

vim.diagnostic.jump({ count = -1 })
pi.diagnostics()
text = last_excerpt()
report("next [d jump to foo focuses only foo", text:find("Undefined global `foo`", 1, true) ~= nil and text:find("Undefined global `baz`", 1, true) == nil and text:find("Outer expression warning", 1, true) == nil, text)

if failed then vim.cmd("cquit") end
print("all passed")
vim.cmd("qa!")
