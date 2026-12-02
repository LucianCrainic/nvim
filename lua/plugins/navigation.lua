local fzf_native_build = vim.fn.executable "make" == 1 and vim.fn.executable "cc" == 1 and "make" or false

return {
  {
    "nvim-telescope/telescope.nvim",
    version = "*",
    cmd = "Telescope",
    dependencies = {
      "nvim-lua/plenary.nvim",
      { "nvim-telescope/telescope-fzf-native.nvim", build = fzf_native_build },
      "nvim-tree/nvim-web-devicons",
    },
    config = function() require("ide.search").setup() end,
  },
  {
    "nvim-neo-tree/neo-tree.nvim",
    branch = "v3.x",
    cmd = "Neotree",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "MunifTanjim/nui.nvim",
      "nvim-tree/nvim-web-devicons",
    },
    config = function() require("ide.navigation").setup() end,
  },
  {
    "folke/todo-comments.nvim",
    event = "BufReadPost",
    cmd = "TodoTelescope",
    dependencies = { "nvim-lua/plenary.nvim" },
    opts = {},
  },
}
