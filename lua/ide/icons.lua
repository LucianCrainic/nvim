-- Nerd Font glyphs are built from their codepoints instead of being pasted as
-- literal characters. Private-use characters are easily blanked by editors,
-- formatters and copy/paste, and an empty string fails silently on screen.
local function glyph(codepoint) return vim.fn.nr2char(codepoint) end

return {
  dashboard = {
    find = glyph(0xF021E),
    new = glyph(0xF0224),
    search = glyph(0xF0349),
    recent = glyph(0xF02DA),
    project = glyph(0xF024B),
    explorer = glyph(0xF0645),
    restore = glyph(0xF006F),
    config = glyph(0xF0493),
    plugins = glyph(0xF03D6),
    keys = glyph(0xF030C),
    quit = glyph(0xF0343),
    bolt = glyph(0xF140B),
  },
  separator = { left = glyph(0xE0B6), right = glyph(0xE0B4) },
  mode = {
    NORMAL = glyph(0xE62B),
    INSERT = glyph(0xF03EB),
    VISUAL = glyph(0xF0489),
    ["V-LINE"] = glyph(0xF0489),
    ["V-BLOCK"] = glyph(0xF0489),
    REPLACE = glyph(0xF0B30),
    COMMAND = glyph(0xF018D),
    TERMINAL = glyph(0xF120),
  },
  git = {
    branch = glyph(0xE0A0),
    added = glyph(0xF457),
    modified = glyph(0xF459),
    removed = glyph(0xF458),
  },
  diagnostics = {
    error = glyph(0xF057),
    warn = glyph(0xF071),
    info = glyph(0xF05A),
    hint = glyph(0xF0335),
  },
  file = { readonly = glyph(0xF023), lsp = glyph(0xF0626), location = glyph(0xE0A1) },
  recording = glyph(0xF044A),
  bug = glyph(0xF188),
  cmdline = {
    cmdline = glyph(0xF120),
    search = glyph(0xF002),
    down = glyph(0xF0140),
    up = glyph(0xF0143),
    lua = glyph(0xE620),
    help = glyph(0xF02D6),
  },
}
