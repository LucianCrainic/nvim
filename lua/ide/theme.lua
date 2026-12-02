local M = { transparent = true }

local palette = {
  background = "#282828",
  panel = "#32302f",
  active = "#3c3836",
  dim = "#a89984",
  muted = "#bdae93",
  text = "#ebdbb2",
  gold = "#fabd2f",
  aqua = "#8ec07c",
  green = "#b8bb26",
  blue = "#83a598",
  purple = "#d3869b",
  red = "#fb4934",
}
M.palette = palette

local robot_tokens = {
  ["@markup.heading"] = {
    "header",
    "headerSettings",
    "headerVariable",
    "headerTestcase",
    "headerTask",
    "headerComment",
    "headerKeyword",
  },
  ["@function"] = { "testcaseName", "keywordName" },
  ["@function.call"] = { "keywordCall", "keywordCallInner", "nameCall" },
  ["@keyword.import"] = { "settingImport" },
  ["@keyword"] = { "setting", "controlFlow", "forSeparator", "var" },
  ["@variable.parameter"] = { "namedArgument" },
  ["@string.documentation"] = { "documentation" },
}

local transparent_groups = {
  "Normal",
  "NormalNC",
  "NormalFloat",
  "Pmenu",
  "SignColumn",
  "EndOfBuffer",
  "MsgArea",
  "StatusLine",
  "StatusLineNC",
  "TabLine",
  "TabLineFill",
  "NeoTreeNormal",
  "NeoTreeNormalNC",
  "NeoTreeEndOfBuffer",
  "TelescopeNormal",
  "TelescopeBorder",
  "WhichKeyNormal",
  "WhichKeyBorder",
  "BlinkCmpMenu",
  "BlinkCmpDoc",
  "BlinkCmpSignatureHelp",
  "BlinkCmpMenuBorder",
  "CmpPmenu",
  "CmpPmenuBorder",
  "CmpDocumentation",
  "NoicePopup",
  "NoicePopupBorder",
  "NoiceCmdlinePopup",
  "NoicePopupmenu",
  "NoiceMini",
  "TermNormal",
  "TerminalNormal",
  "AlphaNormal",
  "BufferLineFill",
  "BufferLineBackground",
  "BufferLineBuffer",
  "BufferLineBufferVisible",
  "BufferLineTab",
  "BufferLineTabSelected",
  "BufferLineTabClose",
}

local function apply_transparency()
  if not M.transparent then return end
  for _, group in ipairs(transparent_groups) do
    local highlights = vim.api.nvim_get_hl(0, { name = group, link = false })
    highlights.bg = "NONE"
    vim.api.nvim_set_hl(0, group, highlights)
  end
end

local function colorscheme_options()
  return {
    contrast = "",
    transparent_mode = M.transparent,
    terminal_colors = true,
    italic = { comments = true, emphasis = true, strings = false, operators = false, folds = true },
    overrides = {
      FloatBorder = { fg = "#d5c4a1", bg = M.transparent and "NONE" or "#282828" },
      DiagnosticError = { fg = "#fb4934" },
      DiagnosticWarn = { fg = "#fabd2f" },
      DiagnosticInfo = { fg = "#83a598" },
      DiagnosticHint = { fg = "#8ec07c" },
      CursorLine = { bg = "#3c3836" },
      Visual = { bg = "#504945" },
    },
  }
end

local function apply_noice_highlights()
  local set = vim.api.nvim_set_hl
  set(0, "NoiceCmdlinePopupBorder", { fg = palette.gold })
  set(0, "NoiceCmdlinePopupTitle", { fg = palette.gold, bold = true })
  set(0, "NoiceCmdlineIcon", { fg = palette.gold })
  set(0, "NoiceCmdlinePopupBorderSearch", { fg = palette.aqua })
  set(0, "NoiceCmdlineIconSearch", { fg = palette.aqua })
  set(0, "NoiceCmdlinePopupBorderLua", { fg = palette.blue })
  set(0, "NoiceCmdlineIconLua", { fg = palette.blue })
end

local function apply_highlights()
  apply_transparency()
  apply_noice_highlights()
  -- Gruvbox leaves @module uncolored for code namespaces, but LaTeX uses it for \begin, \end,
  -- \section and \documentclass, which would otherwise look like plain prose.
  vim.api.nvim_set_hl(0, "@module.latex", { link = "Type" })
  for link, tokens in pairs(robot_tokens) do
    for _, token in ipairs(tokens) do
      vim.api.nvim_set_hl(0, "@lsp.type." .. token .. ".robot", { link = link })
    end
  end
end

local function apply_colorscheme()
  require("gruvbox").setup(colorscheme_options())
  vim.cmd.colorscheme "gruvbox"
  if package.loaded.lualine then pcall(function() require("lualine").setup(M.lualine()) end) end
  if package.loaded.bufferline then pcall(function() require("bufferline").setup(M.bufferline()) end) end
end

function M.setup()
  vim.o.background = "dark"
  local group = vim.api.nvim_create_augroup("IdeThemeTransparency", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = apply_highlights,
  })
  apply_colorscheme()
end

function M.toggle_transparency()
  M.transparent = not M.transparent
  apply_colorscheme()
  vim.notify("Neovim transparency " .. (M.transparent and "enabled" or "disabled"))
end

local icons = require "ide.icons"
local round = icons.separator

local recording_group = vim.api.nvim_create_augroup("IdeStatuslineRecording", { clear = true })
vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave" }, {
  group = recording_group,
  -- reg_recording() still reports the register during RecordingLeave, so refresh after it clears.
  callback = function()
    vim.schedule(function()
      if package.loaded.lualine then require("lualine").refresh() end
    end)
  end,
})

function M.lualine()
  local bg = M.transparent and "NONE" or palette.panel
  local function line_theme(accent)
    return {
      a = { fg = palette.background, bg = accent, gui = "bold" },
      b = { fg = accent, bg = palette.active },
      c = { fg = palette.text, bg = bg },
      x = { fg = palette.muted, bg = bg },
      y = { fg = palette.muted, bg = palette.active },
      z = { fg = palette.background, bg = accent, gui = "bold" },
    }
  end

  local function wide(columns)
    return function() return vim.o.columns >= columns end
  end

  local function lsp_clients()
    local names = {}
    for _, client in ipairs(vim.lsp.get_clients { bufnr = 0 }) do
      if not vim.tbl_contains(names, client.name) then table.insert(names, client.name) end
    end
    if #names == 0 then return "" end
    table.sort(names)
    if #names > 1 then return names[1] .. " +" .. (#names - 1) end
    return names[1]
  end

  local function recording()
    local register = vim.fn.reg_recording()
    return register ~= "" and ("recording @" .. register) or ""
  end

  return {
    options = {
      theme = {
        normal = line_theme(palette.gold),
        insert = line_theme(palette.green),
        visual = line_theme(palette.purple),
        replace = line_theme(palette.red),
        command = line_theme(palette.blue),
        terminal = line_theme(palette.aqua),
        inactive = { c = { fg = palette.dim, bg = bg } },
      },
      globalstatus = true,
      component_separators = "",
      section_separators = { left = round.right, right = round.left },
      disabled_filetypes = { statusline = { "alpha", "neo-tree", "neo-tree-popup" } },
      refresh = { statusline = 1000, tabline = 1000, winbar = 1000 },
    },
    sections = {
      lualine_a = {
        {
          "mode",
          separator = { left = round.left, right = round.right },
          fmt = function(mode)
            local icon = icons.mode[mode] or icons.mode.NORMAL
            if vim.o.columns < 55 then return icon .. " " .. mode:sub(1, 1) end
            return icon .. " " .. mode
          end,
        },
      },
      lualine_b = {
        {
          "branch",
          icon = icons.git.branch,
          cond = wide(72),
          fmt = function(branch)
            return vim.fn.strchars(branch) > 24 and vim.fn.strcharpart(branch, 0, 23) .. "…" or branch
          end,
        },
        {
          "diff",
          cond = wide(106),
          symbols = {
            added = icons.git.added .. " ",
            modified = icons.git.modified .. " ",
            removed = icons.git.removed .. " ",
          },
          diff_color = {
            added = { fg = palette.green },
            modified = { fg = palette.blue },
            removed = { fg = palette.red },
          },
        },
      },
      lualine_c = {
        { "filetype", icon_only = true, padding = { left = 1, right = 0 } },
        {
          "filename",
          path = 4,
          shorting_target = 30,
          fmt = function(filename)
            if vim.o.columns < 78 then filename = vim.fs.basename(filename) end
            local limit = math.max(12, math.floor(vim.o.columns / 3))
            if vim.fn.strchars(filename) <= limit then return filename end
            return "…" .. vim.fn.strcharpart(filename, vim.fn.strchars(filename) - limit + 1)
          end,
          symbols = { modified = "●", readonly = icons.file.readonly, unnamed = "[No Name]" },
        },
        { recording, icon = icons.recording, color = { fg = palette.red, gui = "bold" } },
      },
      lualine_x = {
        {
          "diagnostics",
          sections = { "error", "warn", "info", "hint" },
          symbols = {
            error = icons.diagnostics.error .. " ",
            warn = icons.diagnostics.warn .. " ",
            info = icons.diagnostics.info .. " ",
            hint = icons.diagnostics.hint .. " ",
          },
        },
        { lsp_clients, cond = wide(94), icon = icons.file.lsp, color = { fg = palette.aqua } },
        {
          "encoding",
          cond = function() return vim.o.columns >= 94 and vim.bo.fileencoding ~= "" and vim.bo.fileencoding ~= "utf-8" end,
        },
      },
      lualine_y = {
        { "filetype", icons_enabled = false, cond = wide(62) },
        { "progress", cond = wide(126) },
      },
      lualine_z = {
        {
          "location",
          separator = { left = round.left, right = round.right },
          fmt = function(location) return icons.file.location .. " " .. (location:gsub("%s", "")) end,
        },
      },
    },
    extensions = { "neo-tree", "quickfix", "lazy" },
  }
end

function M.bufferline()
  local bg = M.transparent and "NONE" or palette.panel
  local active = palette.active
  return {
    highlights = {
      fill = { bg = bg },
      background = { fg = palette.dim, bg = bg },
      buffer = { fg = palette.dim, bg = bg },
      buffer_visible = { fg = palette.muted, bg = bg },
      buffer_selected = { fg = palette.gold, bg = active, bold = true, italic = false },
      numbers = { fg = palette.dim, bg = bg },
      numbers_visible = { fg = palette.dim, bg = bg },
      numbers_selected = { fg = palette.muted, bg = active, bold = false, italic = false },
      indicator_selected = { fg = palette.gold, bg = active },
      separator = { fg = "#504945", bg = bg },
      separator_visible = { fg = "#504945", bg = bg },
      separator_selected = { fg = "#504945", bg = bg },
      modified = { fg = palette.aqua, bg = bg },
      modified_visible = { fg = palette.aqua, bg = bg },
      modified_selected = { fg = palette.aqua, bg = active },
    },
    options = {
      mode = "buffers",
      numbers = function(opts) return tostring(opts.ordinal) end,
      diagnostics = "nvim_lsp",
      diagnostics_indicator = function(_, _, counts)
        local labels = {}
        if counts.error then table.insert(labels, " " .. counts.error) end
        if counts.warning then table.insert(labels, " " .. counts.warning) end
        return table.concat(labels, " ")
      end,
      offsets = {
        { filetype = "neo-tree", text = "Files", highlight = "Directory", text_align = "left", separator = true },
      },
      close_command = "bdelete %d",
      right_mouse_command = "bdelete %d",
      left_mouse_command = "buffer %d",
      middle_mouse_command = nil,
      indicator = { style = "icon", icon = "▎" },
      modified_icon = "●",
      left_trunc_marker = "‹",
      right_trunc_marker = "›",
      separator_style = "thin",
      tab_size = 12,
      max_name_length = 24,
      always_show_bufferline = true,
      show_buffer_close_icons = false,
      show_close_icon = false,
      persist_buffer_sort = true,
      sort_by = "insert_after_current",
      themable = true,
    },
  }
end

function M.notify()
  return {
    stages = "fade",
    render = "wrapped-compact",
    timeout = 2500,
    max_width = 60,
    top_down = true,
    -- nvim-notify blends its fade animation against this colour when Normal is transparent.
    background_colour = palette.background,
    icons = {
      ERROR = icons.diagnostics.error .. " ",
      WARN = icons.diagnostics.warn .. " ",
      INFO = icons.diagnostics.info .. " ",
      DEBUG = icons.bug .. " ",
      TRACE = "✎ ",
    },
  }
end

-- Message routes decide where noisy Neovim messages end up once noice owns the UI.
-- Each route is { filter = {...}, view = "mini" | "notify" | ..., opts = { skip = true } }.
local function noice_routes()
  return {
    -- Routine write/undo/change feedback stays visible, but in the quiet corner view instead of a toast.
    {
      view = "mini",
      filter = {
        event = "msg_show",
        any = {
          { find = "%d+L, %d+B" },
          { find = "; after #%d+" },
          { find = "; before #%d+" },
          { find = "%d+ fewer lines" },
          { find = "%d+ more lines" },
          { find = "%d+ lines yanked" },
          { find = "%d+ lines [<>]ed" },
        },
      },
    },
    -- Search wrap-around is already obvious from the cursor jump.
    { filter = { event = "msg_show", find = "^search hit %u+" }, opts = { skip = true } },
    -- Hover on a symbol without documentation is not worth interrupting for.
    { filter = { event = "notify", find = "^No information available$" }, opts = { skip = true } },
  }
end

function M.noice()
  return {
    cmdline = {
      view = "cmdline_popup",
      format = {
        cmdline = { icon = icons.cmdline.cmdline },
        search_down = { icon = icons.cmdline.search .. " " .. icons.cmdline.down },
        search_up = { icon = icons.cmdline.search .. " " .. icons.cmdline.up },
        filter = { icon = "$" },
        lua = { icon = icons.cmdline.lua },
        help = { icon = icons.cmdline.help },
      },
    },
    views = {
      cmdline_popup = {
        position = { row = "40%", col = "50%" },
        size = { width = 64, height = "auto" },
        border = { style = "rounded", padding = { 0, 1 } },
      },
    },
    lsp = {
      override = {
        ["vim.lsp.util.convert_input_to_markdown_lines"] = true,
        ["vim.lsp.util.stylize_markdown"] = true,
      },
      -- Blink already renders signature help; two providers would fight over the same float.
      signature = { enabled = false },
    },
    presets = {
      bottom_search = false,
      command_palette = false,
      long_message_to_split = true,
      lsp_doc_border = true,
    },
    routes = noice_routes(),
  }
end

return M
