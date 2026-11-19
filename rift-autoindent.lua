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
local M = {}
local MODULE = ...

local defaults = {
  enter = true,   -- map Enter in Insert mode
  o = true,       -- map `o` and `O`
  I = true,       -- map `I` and `gI`
  smart = true,   -- one level deeper after an opening bracket; false: keep the indent
}
local opts = {}
for k, v in pairs(defaults) do opts[k] = v end

-- Helpers -------------------------------------------------------------------

local function current_line()
  local row = rift.get_cursor()
  return rift.get_lines(row, row)[1] or ""
end

-- Keymaps run the command through `:lua`: rift refreshes what plugins read
-- (cursor, lines, mode) right before `:lua`, but not before a mapped
-- `editor:run:Command`, which would see the cursor from before the last
-- motion. _rift_commands is rift's table of registered plugin commands.
local function map(mode, keys, name)
  rift.map(mode, keys, string.format("editor:run:lua _rift_commands[%q].fn({})", name))
end

local function chars(s) return utf8.len(s) or #s end

-- Indentation ---------------------------------------------------------------

local CLOSER = { ["{"] = "}", ["("] = ")", ["["] = "]" }

-- One indentation level, matching how this line is indented: a tab for tab
-- indentation, else the file's own step (the smallest space indent in its
-- first 500 lines: 2 in a 2-space Lua file), else rift's tab width.
local function unit(indent)
  if indent:find("\t") then return "\t" end
  local step
  for _, l in ipairs(rift.get_lines(1, math.min(rift.get_line_count(), 500))) do
    local sp = l:match("^( +)%S")
    if sp and (not step or #sp < step) then step = #sp end
  end
  if step then return string.rep(" ", step) end
  if rift.get_expand_tabs() == false then return "\t" end
  return string.rep(" ", rift.get_tab_width() or 4)
end

-- Does `text` (a line, or the part before the cursor) open a block?
local function opens(text)
  if not opts.smart then return false end
  local t = text:gsub("%s+$", "")
  if t:match("[{(%[]$") then return true end
  local ft = rift.get_filetype()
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
  if rift.get_filetype() == "lua" then
    local word = t:match("^([%a_]+)")
    return word == "end" or word == "else" or word == "elseif" or word == "until"
  end
  return false
end

-- Enter in Insert mode ------------------------------------------------------

function M.newline()
  if rift.buf_kind() ~= "file" then
    rift.insert("\n")
    return
  end
  local row, col = rift.get_cursor()
  local line = rift.get_lines(row, row)[1] or ""
  -- The cursor column counts characters; cut the line in bytes.
  local cut = utf8.offset(line, col + 1) or (#line + 1)
  local before, after = line:sub(1, cut - 1), line:sub(cut)
  local indent = line:match("^[ \t]*")

  -- Like Vim's autoindent: whitespace right after the cursor doesn't move
  -- down with the text, and the line left behind loses its trailing
  -- whitespace (so a line that was only indentation ends up empty).
  local lead = after:match("^[ \t]*")
  local rest = after:sub(#lead + 1)
  local trail = before:match("[ \t]*$")
  if #lead > 0 then rift.delete_forward(#lead) end
  if #trail > 0 then rift.delete_before(#trail) end

  if not opens(before) then
    rift.insert("\n" .. indent)
    return
  end

  local inner = indent .. unit(indent)
  local opener = before:gsub("%s+$", ""):sub(-1)
  if CLOSER[opener] and rest:sub(1, 1) == CLOSER[opener] then
    -- {|} -> {, an indented line for the cursor, then } on its own line.
    rift.insert("\n" .. inner .. "\n" .. indent)
    rift.set_cursor(row + 1, chars(inner))
  else
    rift.insert("\n" .. inner)
  end
end

-- o / O ---------------------------------------------------------------------

local function open(action, deeper)
  local indent = ""
  if rift.buf_kind() == "file" then
    local line = current_line()
    indent = line:match("^[ \t]*")
    if deeper(line) then indent = indent .. unit(indent) end
  end
  rift.exec_action(action)
  if indent ~= "" then rift.insert(indent) end
end

function M.open_below() open("mode:open_line_below", opens) end
function M.open_above() open("mode:open_line_above", closes) end

-- I -------------------------------------------------------------------------

function M.insert_nonblank()
  -- Visual mode falls back to Normal-mode keys, so its `I` lands here too.
  -- rift's own `I` inserts on every selected line there: leave it to rift,
  -- along with special buffers (terminal, explorer, ...).
  local kind = rift.buf_kind()
  if rift.get_mode() ~= "normal" or (kind ~= "file" and kind ~= "scratch") then
    rift.exec_action("mode:insert_line_start")
    return
  end
  local row = rift.get_cursor()
  local line = rift.get_lines(row, row)[1] or ""
  rift.set_cursor(row, #line:match("^%s*")) -- %s is ASCII: bytes == chars
  rift.exec_action("mode:insert")
end

-----------------------------------------------------------------------------

function M.setup(user)
  for k, v in pairs(user or {}) do opts[k] = v end
  rift.register_command("NewlineIndent", M.newline,
    "Insert mode Enter: split the line, keeping its indentation")
  rift.register_command("OpenLineBelow", M.open_below,
    "Open a line below, keeping the current line's indentation")
  rift.register_command("OpenLineAbove", M.open_above,
    "Open a line above, keeping the current line's indentation")
  rift.register_command("InsertNonblank", M.insert_nonblank,
    "Insert before the first non-blank character of the line")
  if opts.enter then map("i", "<CR>", "NewlineIndent") end
  if opts.o then
    map("n", "o", "OpenLineBelow")
    map("n", "O", "OpenLineAbove")
  end
  if opts.I then
    map("n", "I", "InsertNonblank")
    rift.map("n", "gI", "mode:insert_line_start")
  end
end

-- Dropped straight into rift's plugins directory rather than require()d
-- from a config: set up with the defaults.
if not MODULE then M.setup() end

return M
