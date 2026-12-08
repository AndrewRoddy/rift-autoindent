# rift-autoindent

Start inserting where Neovim would. rift starts every new line at column 0
(Enter in Insert mode, `o`, `O`), and its `I` inserts before the
indentation.

| Key | Does |
|---|---|
| Enter (Insert) | Splits the line; the new line gets the current line's indentation, one level deeper after an opening bracket |
| Backspace (Insert) | With only spaces before the cursor, deletes back to the previous indent level (column 6 to 4 with 4-space levels, like Neovim's `softtabstop`); anywhere else, one character |
| `o` | Opens a line below, indented the same way |
| `O` | Opens a line above with the current line's indentation, one level deeper when the current line closes a block (`}`, Lua `end`) |
| `I` | Inserts before the first non-blank character (at the end of a line that is only whitespace) |
| `gI` | Inserts at column 0 (rift's old `I`, Neovim's `gI`) |

```rust
    for ending in tags {|        Enter ->      for ending in tags {
                                                  |
    if x {|}                    Enter ->      if x {
                                                  |
                                              }
```

- **One level deeper** when the text before the cursor ends with `{` `(`
  `[`, or `:` in Python, or `then` / `do` / `else` / `repeat` /
  `function(...)` in Lua.
- **Between a pair** (`{|}`, `(|)`, `[|]`) the closer moves to its own line
  and the cursor lands on an indented line between them.
- **One level** is a tab if the line is indented with tabs, otherwise the
  file's own step (the smallest space indent in its first 500 lines, so 2 in
  a 2-space Lua file and 4 in Rust), falling back to rift's tab width.
- Like Vim's autoindent, the line left behind by Enter loses its trailing
  whitespace (pressing Enter twice leaves an empty line, not one full of
  spaces), and whitespace right after the cursor doesn't move down with the
  text.
- Backspace uses the same level as Enter. Tab-indented lines delete one
  tab at a time, as before.
- `u` undoes Enter, `o` or `O` in one step with the rest of the insert.
- In non-file buffers (terminal, explorer, ...) the keys do what rift's do.
- `I` in Visual mode is left to rift, which inserts on every selected line.

`:NewlineIndent`, `:OpenLineBelow`, `:OpenLineAbove` and `:InsertNonblank`
are the commands behind the keys.

## Not like Neovim

- No dedent when you type a closing `}` on a line of its own. The indent
  comes from the bracket before the cursor, not from a parse of the file, so
  a `{` inside a string or comment at the end of a line also indents.
- `.` after `I` repeats as `i` at the cursor, not at the first non-blank:
  the plugin moves the cursor and then starts a plain insert, and that plain
  insert is what rift records.
- No counts (`3Ifoo`, `3o`): rift drops counts before mapped keys.

## Options

```lua
require("rift-autoindent").setup({
  enter = true,   -- map Enter in Insert mode
  backspace = true, -- map Backspace in Insert mode (delete back to the previous indent level)
  o = true,       -- map `o` and `O`
  I = true,       -- map `I` and `gI`
  smart = true,   -- one level deeper after an opening bracket; false = keep indent only
})
```

## Tests

`bash tests/autoindent.sh` types keys into headless rift with `rift-replay`
(it comes with rift) and checks the buffer: 24 cases across Rust, Python
(tabs), Lua (2 spaces) and plain text, including undo.

## Install

`rift-autoindent.lua` is the whole plugin and has no dependencies. Copy it
into rift's plugins directory (`%APPDATA%\rift\plugins` on Windows,
`~/.config/rift/plugins` elsewhere). It sets itself up with the defaults.

To pass options, put it where rift won't load it by itself (any
subdirectory) and `require` it from one of your own plugin files:

```lua
package.path = package.path .. ";" .. "/path/to/rift-autoindent/?.lua"
require("rift-autoindent").setup({ smart = false })
```

Replaces rift-open-line and rift-insert-nonblank. Tested with rift 0.7.7.
