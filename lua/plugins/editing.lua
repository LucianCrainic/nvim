return {
  {
    "nvim-mini/mini.nvim",
    version = false,
    event = "VeryLazy",
    config = function() require("ide.editing").setup() end,
  },
  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    opts = {
      check_ts = true,
      disable_filetype = { "TelescopePrompt", "neo-tree", "alpha" },
    },
  },
  {
    "lukas-reineke/indent-blankline.nvim",
    main = "ibl",
    event = { "BufReadPost", "BufNewFile" },
    opts = function() return require("ide.editing").ibl() end,
    config = function(_, opts)
      local hooks = require "ibl.hooks"
      hooks.register(hooks.type.ACTIVE, function(buf) return not vim.b[buf].ide_large_file end)
      require("ibl").setup(opts)
    end,
  },
  {
    "MagicDuck/grug-far.nvim",
    cmd = { "GrugFar", "GrugFarWithin" },
    dependencies = { "nvim-lua/plenary.nvim" },
    opts = function() return require("ide.search").grug_far_opts() end,
  },
}
