return {
  {
    "ellisonleao/gruvbox.nvim",
    priority = 1000,
    config = function() require("ide.theme").setup() end,
  },
  {
    "nvim-tree/nvim-web-devicons",
    lazy = true,
    opts = {
      override_by_extension = {
        robot = { icon = "󰚩", color = "#8ec07c", name = "RobotFrameworkSuite" },
        resource = { icon = "󰚩", color = "#83a598", name = "RobotFrameworkResource" },
      },
    },
  },
  {
    "goolord/alpha-nvim",
    event = "VimEnter",
    cmd = "Alpha",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function() require("ide.dashboard").setup() end,
  },
  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = function() return require("ide.theme").lualine() end,
  },
  {
    "akinsho/bufferline.nvim",
    version = "*",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = function() return require("ide.theme").bufferline() end,
  },
}
