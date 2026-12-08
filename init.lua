-- rift-autoindent: start inserting where Neovim would, not at column 0.
--
-- rift starts every new line at column 0 (Enter in Insert mode, `o`, `O`)
-- and its `I` inserts before the indentation. This plugin:
--
--   Enter (Insert)  splits the line and indents the new one like the current
--                   line, one level deeper after an opening bracket.
--                   Between a pair ({|}, (|), [|]) the closer goes on its own
--                   line and the cursor lands on an indented line between.
--   o (Normal)      opens a line below with the same indentation, one level
--                   deeper after an opening bracket.
--   O (Normal)      opens a line above with the same indentation, one level
--                   deeper when the current line closes a block (`}`, `end`).
--   Backspace       with only spaces before the cursor, deletes back to the
--   (Insert)        previous indent level instead of one space.
--   I (Normal)      inserts before the first non-blank character.
--   gI (Normal)     inserts at column 0 (rift's old `I`).
--
-- "Opening" means the text before the cursor ends with { ( or [, plus
-- `:` in Python and then/do/else/repeat/function(...) in Lua. One level is a
-- tab if the line is indented with tabs, otherwise the file's own indent
-- step, otherwise rift's tab width.
--
-- `o`/`O` run rift's built-in and then type the indent, so the insert stays
-- one undo step.
local M = {
  name = "rift-autoindent",
  version = "0.3.0",
  api_level = 1,
  options = {
    enter = { type = "boolean", default = true, desc = "Map Enter in Insert mode" },
    backspace = { type = "boolean", default = true, desc = "Map Backspace in Insert mode to delete back to the previous indent level" },
    o = { type = "boolean", default = true, desc = "Map `o` and `O`" },
    I = { type = "boolean", default = true, desc = "Map `I` and `gI`" },
    smart = { type = "boolean", default = true, desc = "One level deeper after an opening bracket" },
  },
}

local opts = { smart = true }

-- Helpers -------------------------------------------------------------------

local function current_line()
  return rift.buf():line(rift.win():cursor().row)
end

-- Type text as if from the keyboard, so it joins the Insert-mode undo step.
local function type_text(text)
  for _, code in utf8.codes(text) do
    rift.action.run("editor:insert", { utf8.char(code) })
  end
end

local function filetype()
  return rift.buf():info().filetype
end

-- Indentation ---------------------------------------------------------------

local CLOSER = { ["{"] = "}", ["("] = ")", ["["] = "]" }

-- One indentation level, matching how this line is indented: a tab for tab
-- indentation, else the file's own step (the smallest space indent in its
-- first 500 lines: 2 in a 2-space Lua file), else rift's tab width.
local function unit(indent)
  if indent:find("\t") then return "\t" end
  local step
  local buf = rift.buf()
  for _, l in ipairs(buf:lines(1, math.min(buf:info().line_count, 500))) do
    local sp = l:match("^( +)%S")
    if sp and (not step or #sp < step) then step = #sp end
  end
  if step then return string.rep(" ", step) end
  if buf:opt("expandtabs") == false then return "\t" end
  return string.rep(" ", buf:opt("tabwidth") or 4)
end

-- Does `text` (a line, or the part before the cursor) open a block?
local function opens(text)
  if not opts.smart then return false end
  local t = text:gsub("%s+$", "")
  if t:match("[{(%[]$") then return true end
  local ft = filetype()
  if ft == "python" then return t:match(":$") ~= nil end
  if ft == "lua" then
    local word = t:match("([%a_]+)$")
    if word == "then" or word == "do" or word == "else" or word == "repeat" then return true end
    if t:match("function%s*[%w_.:]*%s*%b()$") then return true end
  end
  return false
end

-- Does `line` start by closing a block (so the line above it is inside)?
local function closes(line)
  if not opts.smart then return false end
  local t = line:match("^[ \t]*(.-)%s*$")
  if t:match("^[}%)%]]") then return true end
  if filetype() == "lua" then
    local word = t:match("^([%a_]+)")
    return word == "end" or word == "else" or word == "elseif" or word == "until"
  end
  return false
end

-- Enter in Insert mode ------------------------------------------------------

function M.newline()
  local buf = rift.buf()
  if buf:info().kind ~= "file" then
    type_text("\n")
    return
  end
  local win = rift.win()
  local cur = win:cursor()
  local row = cur.row
  local line = buf:line(row)
  -- Columns are bytes.
  local before, after = line:sub(1, cur.col), line:sub(cur.col + 1)
  local indent = line:match("^[ \t]*")

  -- Like Vim's autoindent: whitespace right after the cursor doesn't move
  -- down with the text, and the line left behind loses its trailing
  -- whitespace (so a line that was only indentation ends up empty).
  local lead = after:match("^[ \t]*")
  local rest = after:sub(#lead + 1)
  local trail = before:match("[ \t]*$")
  local kept = before:sub(1, #before - #trail)

  -- Replace the whitespace around the cursor with the line break and the
  -- new indentation, then put the cursor where typing goes on.
  local text, at
  if not opens(before) then
    text = "\n" .. indent
    at = { row = row + 1, col = #indent }
  else
    local inner = indent .. unit(indent)
    local opener = before:gsub("%s+$", ""):sub(-1)
    if CLOSER[opener] and rest:sub(1, 1) == CLOSER[opener] then
      -- {|} -> {, an indented line for the cursor, then } on its own line.
      text = "\n" .. inner .. "\n" .. indent
    else
      text = "\n" .. inner
    end
    at = { row = row + 1, col = #inner }
  end
  buf:set_text({ start = { row = row, col = #kept }, stop = { row = row, col = cur.col + #lead } }, text)
  win:set_cursor(at)
end

-- Backspace in Insert mode --------------------------------------------------

-- Like Neovim's softtabstop: when only spaces are before the cursor, delete
-- back to the previous indent level (column 6 -> 4 with 4-space levels).
-- Anywhere else, one character as usual.
function M.backspace()
  local buf = rift.buf()
  local n = 1
  if buf:info().kind == "file" then
    local cur = rift.win():cursor()
    local before = buf:line(cur.row):sub(1, cur.col)
    if #before > 0 and not before:find("[^ ]") then
      local u = unit(before)
      local step = u == "\t" and (buf:opt("tabwidth") or 4) or #u
      n = (#before - 1) % step + 1
    end
  end
  -- Each delete_back joins the Insert-mode undo step like a typed Backspace.
  for _ = 1, n do rift.action.run("editor:delete_back") end
end

-- o / O ---------------------------------------------------------------------

local function open(action, deeper)
  local indent = ""
  if rift.buf():info().kind == "file" then
    local line = current_line()
    indent = line:match("^[ \t]*")
    if deeper(line) then indent = indent .. unit(indent) end
  end
  rift.action.run(action)
  if indent ~= "" then type_text(indent) end
end

function M.open_below() open("mode:open_line_below", opens) end
function M.open_above() open("mode:open_line_above", closes) end

-- I -------------------------------------------------------------------------

function M.insert_nonblank()
  -- Visual mode falls back to Normal-mode keys, so its `I` lands here too.
  -- rift's own `I` inserts on every selected line there: leave it to rift,
  -- along with special buffers (terminal, explorer, ...).
  local kind = rift.buf():info().kind
  if rift.mode.get() ~= "normal" or (kind ~= "file" and kind ~= "scratch") then
    rift.action.run("mode:insert_line_start")
    return
  end
  local win = rift.win()
  local row = win:cursor().row
  win:set_cursor({ row = row, col = #current_line():match("^%s*") })
  rift.action.run("mode:insert")
end

-----------------------------------------------------------------------------

function M.setup(o)
  opts = o
  if opts.enter then
    rift.map.set("i", "<CR>", M.newline, { desc = "Split the line, keeping its indentation" })
  end
  if opts.backspace then
    rift.map.set("i", "<BS>", M.backspace, { desc = "Delete back to the previous indent level" })
  end
  if opts.o then
    rift.map.set("n", "o", M.open_below, { desc = "Open a line below, keeping the indentation" })
    rift.map.set("n", "O", M.open_above, { desc = "Open a line above, keeping the indentation" })
  end
  if opts.I then
    rift.map.set("n", "I", M.insert_nonblank, { desc = "Insert before the first non-blank character" })
    rift.map.set("n", "gI", "mode:insert_line_start", { desc = "Insert at column 0" })
  end
end

return M
