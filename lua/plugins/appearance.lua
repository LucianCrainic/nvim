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
    "rcarriga/nvim-notify",
    lazy = true,
    opts = function() return require("ide.theme").notify() end,
  },
  {
    "folke/noice.nvim",
    event = "VeryLazy",
    -- Headless runs (tests, scripts) have no screen to float a command line on.
    cond = function() return #vim.api.nvim_list_uis() > 0 end,
    dependencies = { "MunifTanjim/nui.nvim", "rcarriga/nvim-notify" },
    opts = function() return require("ide.theme").noice() end,
    config = function(_, opts)
      -- noice draws the command line in a float, so the reserved bottom row is no longer needed.
      vim.o.cmdheight = 0
      require("noice").setup(opts)
    end,
  },
  {
    "akinsho/bufferline.nvim",
    version = "*",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = function() return require("ide.theme").bufferline() end,
  },
}
