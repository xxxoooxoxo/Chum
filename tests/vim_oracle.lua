-- Runs Vim cases through a real Neovim and writes what it did.
--   nvim --headless --clean -l tests/vim_oracle.lua cases.txt expected.txt
-- A case is a line of text, cursor and keys, split by tabs. The result adds the text, cursor,
-- mode, where the selection began, and the unnamed register with its type.
local from, to = arg[1], arg[2]
local o = vim.o
o.ignorecase, o.smartcase = true, true
o.shiftwidth, o.expandtab, o.tabstop, o.smarttab = 2, true, 4, false
o.copyindent = true
o.wrap, o.columns, o.lines = false, 400, 60
o.formatoptions, o.comments = "", ""
o.swapfile, o.undofile, o.shadafile = false, false, "NONE"
o.report, o.more, o.belloff = 99999, false, "all"
o.showmode, o.showcmd, o.ruler = false, false, false
-- Leave out the plugins that Neovim comes with, which change some keys.
for _, k in ipairs({ "%", "g%", "[%", "]%", "a%", "gc", "gcc", "in", "an" }) do
  for _, m in ipairs({ "n", "x", "o" }) do pcall(vim.keymap.del, m, k) end
end

local named = { ["\\n"] = "\n", ["\\t"] = "\t", ["\\\\"] = "\\" }
local function plain(s)
  return (s:gsub("\\x(%x%x)", function(h) return "\1" .. h .. "\1" end):gsub("\\[nt\\]", named)
    :gsub("\1(%x%x)\1", function(h) return string.char(tonumber(h, 16)) end))
end
local function safe(s)
  return (s:gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\t", "\\t")
    :gsub("[%z\1-\31\127]", function(c) return ("\\x%02x"):format(c:byte()) end))
end

local buf
-- A new buffer each time, so nothing can be undone into the case before.
local function fill(text, at)
  local old = buf
  buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_win_set_buf(0, buf)
  if old then vim.api.nvim_buf_delete(old, { force = true }) end
  vim.bo[buf].undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, true, vim.split(text, "\n", { plain = true }))
  vim.bo[buf].undolevels = 1000
  local before = text:sub(1, at)
  local _, line = before:gsub("\n", "")
  vim.api.nvim_win_set_cursor(0, { line + 1, #before:match("[^\n]*$") })
end
-- `silent` stops messages, which would otherwise wait to be read. It also means that a search or mark
-- that isn't there doesn't end a macro, as it would when typed, so `macros` in vim.py avoids those.
local function feed(keys)
  vim.g.keys = keys
  pcall(vim.cmd, "silent call feedkeys(g:keys, 'tx')")
end
local function offset(line, col)
  return vim.api.nvim_buf_get_offset(buf, line - 1) + col
end

local names = "abcdefghijklmnopqrstuvwxyz0123456789-"
local out = assert(io.open(to, "w"))
for row in io.lines(from) do
  local text, at, keys = row:match("^([^\t]*)\t(%d+)\t([^\t]*)")
  -- Start from the same small history every time.
  feed("\27\27")
  if vim.fn.reg_recording() ~= "" then feed("q") end
  fill("aQb Q", 0)
  for c in names:gmatch(".") do vim.fn.setreg(c, {}) end
  feed(":s/Q/Q/\r0fQrQ/Q\r0yl")
  fill(plain(text), tonumber(at))
  vim.cmd("silent! delmarks! | delmarks <>[]^. | clearjumps")
  feed(plain(keys))
  local got = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, true), "\n")
  local mode = vim.fn.mode()
  local pos, start = vim.fn.getpos("."), vim.fn.getpos("v")
  -- Some `:` commands leave the cursor past the end until the next key.
  local row_text = vim.fn.getline(pos[2])
  if mode == "n" and pos[3] > #row_text and #row_text > 0 then
    pos[3] = vim.fn.byteidx(row_text, vim.fn.strcharlen(row_text) - 1) + 1
  end
  local cur = offset(pos[2], pos[3] - 1)
  local anchor = (mode == "v" or mode == "V") and offset(start[2], start[3] - 1) or cur
  local reg = vim.fn.getreg('"')
  local kind = vim.fn.getregtype('"')
  if kind == "V" then reg = reg:sub(1, -2) end
  if mode ~= "n" then feed("\27") end
  out:write(row, "\t", safe(got), "\t", cur, "\t", mode, "\t", anchor, "\t", safe(reg), "\t", kind, "\n")
end
out:close()
vim.cmd("qa!")
