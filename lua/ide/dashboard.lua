local M = {}

local function feed(keys)
  local termcodes = vim.api.nvim_replace_termcodes(keys, true, false, true)
  vim.api.nvim_feedkeys(termcodes, "m", false)
end

local entries = {
  { "f", "Find files", "<leader>ff", "", "Files" },
  { "n", "New file", "<leader>an", "", "New" },
  { "s", "Search project text", "<leader>sg", "", "Search" },
  { "r", "Recent files", "<leader>fr", "", "Recent" },
  { "p", "Open project", "<leader>pp", "", "Project" },
  { "e", "File explorer", "<leader>ee", "󰙅", "Explorer" },
  { "l", "Restore previous session", "<leader>ql", "󰁯", "Restore" },
  { "c", "Neovim configuration", "<leader>ac", "", "Config" },
  { "u", "Manage plugins", "<leader>ap", "󰏖", "Plugins" },
  { "?", "Inspect shortcuts", "<leader>hk", "󰌌", "Shortcuts" },
  { "q", "Quit Neovim", "<leader>qq", "󰗼", "Quit" },
}

local function dashboard_button(item, width)
  local key, label, mapping, icon, compact_label = item[1], item[2], item[3], item[4], item[5]
  local ok, registered = pcall(function() return require("core.keys").lookup(mapping, "n") end)
  if ok and registered then label = registered.desc end
  local leader_mapping = mapping:gsub("<leader>", "")
  local text = width < 54 and string.format("%s %s · Space %s", icon, compact_label, leader_mapping)
    or string.format("%s %-25s Space %s", icon, label, leader_mapping)
  local function action()
    if key == "n" then
      vim.cmd.enew()
    elseif key == "q" then
      vim.cmd.qall()
    else
      feed(mapping)
    end
  end
  return {
    type = "button",
    val = text,
    on_press = action,
    opts = {
      position = "center",
      shortcut = key,
      align_shortcut = "left",
      width = width,
      cursor = 3,
      hl = "AlphaButtons",
      hl_shortcut = "GruvboxYellow",
      keymap = { "n", key, action, { silent = true, nowait = true } },
    },
  }
end

function M.setup()
  local alpha = require "alpha"
  alpha.setup {
    layout = {
      { type = "padding", val = 1 },
      {
        type = "text",
        val = {
          [[     /\_/\        /\_/\     ]],
          [[    ( o.o )      ( ^.^ )    ]],
          [[     > ^ <        > ^ <     ]],
          [[   _/     \_    _/     \_   ]],
          [[  (_______)    (_______)  ]],
        },
        opts = { position = "center", hl = "GruvboxYellow" },
      },
      { type = "padding", val = 2 },
      {
        type = "group",
        val = function()
          local width = math.max(30, math.min(64, vim.o.columns - 8))
          local buttons = {}
          for _, item in ipairs(entries) do
            buttons[#buttons + 1] = dashboard_button(item, width)
          end
          return buttons
        end,
        opts = { spacing = 0 },
      },
      { type = "padding", val = 1 },
      {
        type = "text",
        val = function()
          return "Neovim "
            .. tostring(vim.version().major)
            .. "."
            .. tostring(vim.version().minor)
            .. "  ·  Gruvbox Dark"
        end,
        opts = { position = "center", hl = "GruvboxGray" },
      },
    },
    opts = {
      margin = 4,
      setup = function()
        vim.api.nvim_create_autocmd("VimResized", {
          callback = function()
            if vim.bo.filetype == "alpha" then
              pcall(vim.cmd.AlphaRedraw)
              pcall(vim.cmd.AlphaRemap)
            end
          end,
        })
      end,
    },
  }
end

function M.open() vim.cmd "Alpha" end

return M
