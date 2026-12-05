-- Robot Framework colours matching VSCode with RobotCode and Gruvbox Dark.
--
-- VSCode paints Robot files in two layers. RobotCode's TextMate grammar is the base, and the
-- RobotCode language server's semantic tokens overlay it. Neovim gets the same two layers:
--   * languages.robot_grammar ports the grammar, and this module paints its spans as extmarks
--     (priority 101 and up). Tree-sitter only supplies folds and spell regions for Robot.
--   * @lsp.type.*.robot and @lsp.mod.*.robot style the same RobotCode tokens (priority 125+).
-- The styles below are the ones VSCode resolves from the Gruvbox theme, RobotCode's scope
-- mapping and RobotCode's default font styles.
local M = {}

local grammar = require "languages.robot_grammar"
local ns = vim.api.nvim_create_namespace "IdeRobotSyntax"
local PRIORITY = vim.hl.priorities.treesitter + 1

-- A style is { colour, font }. Colours name gruvbox.nvim palette entries. In a semantic style, a
-- font string replaces the bold, italic and underline of the base layer, which is how VSCode
-- applies a semantic style that defines a font style. A font starting with + only adds to it.
local semantic_types = {
  header = { "bright_red" },
  headerSettings = { "bright_red", "bold underline" },
  headerVariable = { "bright_red", "bold underline" },
  headerTestcase = { "bright_red", "bold underline" },
  headerTask = { "bright_red", "bold underline" },
  headerKeyword = { "bright_red", "bold underline" },
  headerComment = { "bright_red", "bold italic underline" },
  setting = { "bright_red" },
  settingImport = { "bright_red", "italic" },
  testcaseName = { "bright_yellow", "bold italic" },
  keywordName = { "bright_yellow", "bold italic" },
  keywordCall = { "bright_yellow" },
  keywordCallInner = { "bright_yellow", "italic" },
  nameCall = { "bright_yellow" },
  namespace = { "bright_yellow" },
  controlFlow = { "bright_red" },
  bddPrefix = { "bright_red" },
  forSeparator = { "bright_aqua" },
  continuation = { "bright_aqua" },
  separator = { "bright_aqua" },
  terminator = { "bright_aqua" },
  operator = { "bright_aqua" },
  argument = { "bright_green" },
  -- Gruvbox gives the generic `variable` and `parameter` token types their own colours, and in
  -- VSCode a theme's semantic colours win over RobotCode's scope mapping.
  variable = { "light1" },
  parameter = { "bright_blue" },
  variableExpression = { "bright_blue" },
  namedArgument = { "bright_blue" },
  variableBegin = { "light4" },
  variableEnd = { "light4" },
  expressionBegin = { "light4" },
  expressionEnd = { "light4" },
  escape = { "bright_purple" },
  var = { "bright_orange" },
  type = { "bright_yellow" },
  error = { "neutral_red" },
  config = { "gray", "bold" },
  comment = { "gray", "italic" },
  documentation = {},
}

local semantic_modifiers = {
  builtin = { nil, "+italic" },
  embedded = { nil, "+italic" },
  documentation = { nil, "+italic" },
}

-- Base layer: the colours of the TextMate scopes, by robot_grammar group.
local base = {
  ["@comment"] = { "gray", "italic" },
  ["@markup.heading"] = { "bright_red", "bold underline" },
  ["@markup.heading.comment"] = { "bright_red", "bold italic underline" },
  ["@keyword"] = { "bright_red" },
  ["@keyword.import"] = { "bright_red", "italic" },
  ["@function"] = { "bright_yellow", "bold italic" },
  ["@function.call"] = { "bright_yellow" },
  ["@function.builtin"] = { "bright_orange" },
  ["@type.builtin"] = { "bright_yellow" },
  ["@string"] = { "bright_green" },
  ["@string.escape"] = { "bright_purple" },
  ["@variable"] = { "bright_blue" },
  ["@punctuation.special"] = { "light4" },
  ["@operator"] = { "bright_aqua" },
  ["@number"] = { "bright_purple" },
  ["@constant.builtin"] = { "bright_purple" },
  ["@markup.strong"] = { nil, "+bold" },
  ["@markup.italic"] = { nil, "+italic" },
}

local function to_hl(style, palette, replace)
  local colour, font = style[1], style[2]
  local hl = { fg = colour and palette[colour] or nil }
  if font then
    for word in font:gmatch "%a+" do
      hl[word] = true
    end
    if replace and font:sub(1, 1) ~= "+" then hl.nocombine = true end
  end
  return hl
end

function M.apply_highlights()
  local ok, gruvbox = pcall(require, "gruvbox")
  if not ok then return end
  local palette = gruvbox.palette
  local set = vim.api.nvim_set_hl
  for group, style in pairs(base) do
    set(0, group .. ".robot", to_hl(style, palette, false))
  end
  for token, style in pairs(semantic_types) do
    set(0, "@lsp.type." .. token .. ".robot", to_hl(style, palette, true))
  end
  for modifier, style in pairs(semantic_modifiers) do
    set(0, "@lsp.mod." .. modifier .. ".robot", to_hl(style, palette, true))
  end
end

-- Painting. states[i] is the grammar state at the start of line i (1-based). An edit discards the
-- states from its first line, and repainting continues past the edit until a line ends in the
-- same state as before, which is how TextMate engines avoid retokenizing a whole file.
local buffers = {}

local function paint_line(buf, row, spans)
  vim.api.nvim_buf_clear_namespace(buf, ns, row, row + 1)
  for _, span in ipairs(spans) do
    vim.api.nvim_buf_set_extmark(buf, ns, row, span[1], {
      end_col = span[2],
      hl_group = span[3] .. ".robot",
      priority = PRIORITY + span[4],
      strict = false,
    })
  end
end

local function repaint(buf)
  local data = buffers[buf]
  if not data or not vim.api.nvim_buf_is_valid(buf) then return end
  local first, last = data.dirty_from, data.dirty_to
  data.dirty_from, data.dirty_to = nil, nil
  if not first then return end
  local count = vim.api.nvim_buf_line_count(buf)
  local states = data.states
  local state = states[first] or grammar.initial_state()
  local row = first
  while row <= count do
    local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
    local spans, next_state = grammar.tokenize(line, state)
    paint_line(buf, row - 1, spans)
    local previous = states[row + 1]
    states[row + 1] = next_state
    state = next_state
    if row >= last and previous and grammar.state_key(previous) == grammar.state_key(next_state) then break end
    row = row + 1
  end
end

local function mark_dirty(buf, first, last)
  local data = buffers[buf]
  data.dirty_from = math.min(data.dirty_from or first, first)
  data.dirty_to = math.max(data.dirty_to or last, last)
  if data.scheduled then return end
  data.scheduled = true
  vim.schedule(function()
    if not buffers[buf] then return end
    data.scheduled = false
    repaint(buf)
  end)
end

function M.attach(buf)
  buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
  if buffers[buf] then return end
  buffers[buf] = { states = { grammar.initial_state() } }
  vim.api.nvim_buf_attach(buf, false, {
    on_lines = function(_, _, _, first, last_old, last_new)
      local data = buffers[buf]
      if not data then return true end
      -- Shift the cached states of the lines below the edit to their new positions.
      local delta = last_new - last_old
      if delta > 0 then
        for _ = 1, delta do
          table.insert(data.states, first + 2, false)
        end
      elseif delta < 0 then
        for _ = 1, -delta do
          table.remove(data.states, first + 2)
        end
      end
      mark_dirty(buf, first + 1, last_new + 1)
    end,
    on_reload = function()
      buffers[buf].states = { grammar.initial_state() }
      mark_dirty(buf, 1, vim.api.nvim_buf_line_count(buf))
    end,
    on_detach = function() buffers[buf] = nil end,
  })
  mark_dirty(buf, 1, vim.api.nvim_buf_line_count(buf))
  repaint(buf)
end

function M.detach(buf)
  buffers[buf] = nil
  if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
end

M.namespace = ns

function M.setup()
  local group = vim.api.nvim_create_augroup("IdeRobotSyntax", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(args)
      if vim.bo[args.buf].filetype == "robot" then
        M.attach(args.buf)
      elseif buffers[args.buf] then
        M.detach(args.buf)
      end
    end,
  })
end

return M
