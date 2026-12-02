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

local function apply_highlights()
  apply_transparency()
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

function M.lualine()
  local bg = M.transparent and "NONE" or palette.panel
  local function line_theme(accent)
    return {
      a = { fg = palette.background, bg = accent, gui = "bold" },
      b = { fg = palette.muted, bg = bg },
      c = { fg = palette.text, bg = bg },
      x = { fg = palette.muted, bg = bg },
      y = { fg = palette.dim, bg = bg },
      z = { fg = palette.text, bg = palette.active, gui = "bold" },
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
      section_separators = "",
      disabled_filetypes = { statusline = { "alpha", "neo-tree", "neo-tree-popup" } },
      refresh = { statusline = 1000, tabline = 1000, winbar = 1000 },
    },
    sections = {
      lualine_a = { { "mode", fmt = function(mode) return vim.o.columns < 55 and mode:sub(1, 1) or mode end } },
      lualine_b = {
        {
          "branch",
          icon = "",
          cond = wide(72),
          fmt = function(branch)
            return vim.fn.strchars(branch) > 24 and vim.fn.strcharpart(branch, 0, 23) .. "…" or branch
          end,
        },
        { "diff", cond = wide(106), symbols = { added = "+", modified = "~", removed = "−" } },
      },
      lualine_c = {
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
          symbols = { modified = "●", readonly = "", unnamed = "[No Name]" },
        },
      },
      lualine_x = {
        { "diagnostics", sections = { "error", "warn" }, symbols = { error = " ", warn = " " } },
        { lsp_clients, cond = wide(94), icon = "󰘦", color = { fg = palette.aqua, bg = bg } },
        {
          "encoding",
          cond = function() return vim.o.columns >= 94 and vim.bo.fileencoding ~= "" and vim.bo.fileencoding ~= "utf-8" end,
        },
        { "filetype", icons_enabled = false, cond = wide(62) },
      },
      lualine_y = { { "progress", cond = wide(126) } },
      lualine_z = { { "location", fmt = function(location) return (location:gsub("%s", "")) end } },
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

return M
