return {
  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = function() return require("ide.git").gitsigns() end,
  },
  {
    -- Maintained fork of sindrets/diffview.nvim with the same commands and module.
    "dlyongemallo/diffview-plus.nvim",
    main = "diffview",
    cmd = { "DiffviewOpen", "DiffviewFileHistory", "DiffviewClose" },
    dependencies = { "nvim-lua/plenary.nvim", "nvim-tree/nvim-web-devicons" },
    opts = function() return require("ide.git").diffview() end,
  },
  {
    "spacedentist/resolve.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = { default_keymaps = false },
  },
  {
    "kdheepak/lazygit.nvim",
    cmd = "LazyGit",
    dependencies = { "nvim-lua/plenary.nvim" },
    init = function() vim.g.lazygit_floating_window_winblend = 0 end,
  },
}
