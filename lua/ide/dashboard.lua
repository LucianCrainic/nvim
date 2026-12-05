local M = {}

local icons = require("ide.icons").dashboard

local function feed(keys)
  local termcodes = vim.api.nvim_replace_termcodes(keys, true, false, true)
  vim.api.nvim_feedkeys(termcodes, "m", false)
end

local entries = {
  { "f", "Find files", "<leader>ff", icons.find, "Files" },
  { "n", "New file", "<leader>an", icons.new, "New" },
  { "s", "Search project text", "<leader>sg", icons.search, "Search" },
  { "r", "Recent files", "<leader>fr", icons.recent, "Recent" },
  { "p", "Open project", "<leader>pp", icons.project, "Project" },
  { "e", "File explorer", "<leader>ee", icons.explorer, "Explorer" },
  { "l", "Restore previous session", "<leader>ql", icons.restore, "Restore" },
  { "c", "Neovim configuration", "<leader>ac", icons.config, "Config" },
  { "u", "Manage plugins", "<leader>ap", icons.plugins, "Plugins" },
  { "?", "Inspect shortcuts", "<leader>hk", icons.keys, "Shortcuts" },
  { "q", "Quit Neovim", "<leader>qq", icons.quit, "Quit" },
}

-- Each logo row gets its own Gruvbox accent so the title reads as a vertical gradient.
local gradient = { "GruvboxRed", "GruvboxOrange", "GruvboxYellow", "GruvboxGreen", "GruvboxAqua", "GruvboxBlue" }

local logos = {
  wide = {
    [[███╗   ██╗███████╗ ██████╗ ██╗   ██╗██╗███╗   ███╗]],
    [[████╗  ██║██╔════╝██╔═══██╗██║   ██║██║████╗ ████║]],
    [[██╔██╗ ██║█████╗  ██║   ██║██║   ██║██║██╔████╔██║]],
    [[██║╚██╗██║██╔══╝  ██║   ██║╚██╗ ██╔╝██║██║╚██╔╝██║]],
    [[██║ ╚████║███████╗╚██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║]],
    [[╚═╝  ╚═══╝╚══════╝ ╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝]],
  },
  compact = {
    [[╔╗╔┌─┐┌─┐┬  ┬┬┌┬┐]],
    [[║║║├┤ │ │└┐┌┘││││]],
    [[╝╚╝└─┘└─┘ └┘ ┴┴ ┴]],
  },
}

-- Cats have exactly as many rows as the logo they sit beside, with tails curling outwards.
local cats = {
  wide = {
    left = {
      [[   /\_/\   ]],
      [[  ( o.o )  ]],
      [[   > ^ <   ]],
      [[  /     \  ]],
      [[ (|     |) ]],
      [[~~\_____/  ]],
    },
    right = {
      [[   /\_/\   ]],
      [[  ( ^.^ )  ]],
      [[   > ^ <   ]],
      [[  /     \  ]],
      [[ (|     |) ]],
      [[  \_____/~~]],
    },
  },
  compact = {
    left = { [[ /\_/\ ]], [[( o.o )]], [[ > ^ < ]] },
    right = { [[ /\_/\ ]], [[( ^.^ )]], [[ > ^ < ]] },
  },
}

local cat_gap = "   "

-- "full": big cats around the big logo; "wide": big logo alone; "compact": small cats and small logo.
local function tier()
  if vim.o.columns < 58 or vim.o.lines < 28 then return "compact" end
  if vim.o.columns >= 86 then return "full" end
  return "wide"
end

local function roomy() return vim.o.lines >= 44 end

local function header()
  local current = tier()
  local logo = current == "compact" and logos.compact or logos.wide
  local pair = (current == "full" and cats.wide) or (current == "compact" and vim.o.columns >= 40 and cats.compact) or nil
  local lines, hl = {}, {}
  for index, row in ipairs(logo) do
    local color = gradient[math.floor((index - 1) * #gradient / #logo) + 1]
    if pair then
      local left = pair.left[index] .. cat_gap
      lines[index] = left .. row .. cat_gap .. pair.right[index]
      hl[index] = {
        { "DashboardCat", 0, #left },
        { color, #left, #left + #row },
        { "DashboardCat", #left + #row, -1 },
      }
    else
      lines[index] = row
      hl[index] = { { color, 0, -1 } }
    end
  end
  return lines, hl
end

local function set_highlights()
  local palette = require("ide.theme").palette
  vim.api.nvim_set_hl(0, "DashboardCat", { fg = palette.muted })
  vim.api.nvim_set_hl(0, "DashboardKey", { fg = palette.background, bg = palette.gold, bold = true })
  vim.api.nvim_set_hl(0, "DashboardIcon", { fg = palette.aqua })
  vim.api.nvim_set_hl(0, "DashboardDesc", { fg = palette.text })
  vim.api.nvim_set_hl(0, "DashboardHint", { fg = "#7c6f64" })
  vim.api.nvim_set_hl(0, "DashboardFooter", { fg = palette.dim, italic = true })
end

local function dashboard_button(item, width)
  local key, label, mapping, icon, compact_label = item[1], item[2], item[3], item[4], item[5]
  local ok, registered = pcall(function() return require("core.keys").lookup(mapping, "n") end)
  if ok and registered then label = registered.desc end
  if width < 48 then label = compact_label end

  local chip = " " .. key .. " "
  local hint = "Space " .. mapping:gsub("<leader>", "") .. "  "
  local head = icon .. "  " .. label
  local gap = width - vim.fn.strdisplaywidth(head) - vim.fn.strdisplaywidth(hint) - #chip
  if gap < 1 then
    head = icon .. "  " .. compact_label
    gap = math.max(1, width - vim.fn.strdisplaywidth(head) - vim.fn.strdisplaywidth(hint) - #chip)
  end
  local text = head .. string.rep(" ", gap) .. hint

  local function action()
    if key == "n" then
      vim.cmd.enew()
    elseif key == "q" then
      vim.cmd.qall()
    else
      feed(mapping)
    end
  end

  local hint_start = #head + gap
  return {
    type = "button",
    val = text,
    on_press = action,
    opts = {
      position = "center",
      shortcut = chip,
      align_shortcut = "right",
      width = width,
      cursor = 0,
      hl = {
        { "DashboardIcon", 0, #icon },
        { "DashboardDesc", #icon, hint_start },
        { "DashboardHint", hint_start, -1 },
      },
      hl_shortcut = "DashboardKey",
      keymap = { "n", key, action, { silent = true, nowait = true } },
    },
  }
end

local function buttons()
  local width = math.max(30, math.min(56, vim.o.columns - 8))
  local list = {}
  for index, item in ipairs(entries) do
    if index > 1 and roomy() then list[#list + 1] = { type = "padding", val = 1 } end
    list[#list + 1] = dashboard_button(item, width)
  end
  return list
end

local function subtitle()
  local version = vim.version()
  local date = string.format("%s, %d %s", os.date "%A", tonumber(os.date "%d"), os.date "%B")
  return string.format("%s   ·   Neovim %d.%d.%d", date, version.major, version.minor, version.patch)
end

local function footer()
  local ok, lazy = pcall(require, "lazy")
  if not ok then return "" end
  local stats = lazy.stats()
  local loaded = string.format("%s %d/%d plugins loaded", icons.bolt, stats.loaded, stats.count)
  if stats.startuptime > 0 then loaded = loaded .. string.format(" in %.1f ms", stats.startuptime) end
  return loaded
end

-- Height of everything below the top padding, used to centre the block vertically.
local function content_height()
  local logo_height = tier() == "compact" and #logos.compact or #logos.wide
  local button_rows = roomy() and (#entries * 2 - 1) or #entries
  return logo_height + 1 + 1 + 2 + button_rows + 2 + 1
end

function M.setup()
  local alpha = require "alpha"
  set_highlights()

  alpha.setup {
    layout = {
      { type = "padding", val = function() return math.max(1, math.floor((vim.o.lines - content_height()) / 2) - 1) end },
      {
        -- A group is re-evaluated on every redraw, so the header and its per-row
        -- highlights can switch together when the terminal is resized.
        type = "group",
        val = function()
          local lines, hl = header()
          return { { type = "text", val = lines, opts = { position = "center", hl = hl } } }
        end,
      },
      { type = "padding", val = 1 },
      { type = "text", val = subtitle, opts = { position = "center", hl = "DashboardFooter" } },
      { type = "padding", val = 2 },
      { type = "group", val = buttons, opts = { spacing = 0 } },
      { type = "padding", val = 2 },
      { type = "text", val = footer, opts = { position = "center", hl = "DashboardFooter" } },
    },
    opts = {
      margin = 4,
      setup = function()
        local group = vim.api.nvim_create_augroup("IdeDashboard", { clear = true })
        vim.api.nvim_create_autocmd("VimResized", {
          group = group,
          callback = function()
            if vim.bo.filetype == "alpha" then
              pcall(vim.cmd.AlphaRedraw)
              pcall(vim.cmd.AlphaRemap)
            end
          end,
        })
        vim.api.nvim_create_autocmd("User", {
          group = group,
          pattern = "LazyVimStarted",
          callback = function()
            if vim.bo.filetype == "alpha" then pcall(vim.cmd.AlphaRedraw) end
          end,
        })
        vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
      end,
    },
  }
end

function M.open() vim.cmd "Alpha" end

return M
