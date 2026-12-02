return {
  {
    "folke/which-key.nvim",
    lazy = false,
    opts = {
      preset = "modern",
      delay = 0,
      win = { border = "rounded" },
    },
    config = function(_, opts) require("core.keys").which_key(opts) end,
  },
  {
    "folke/trouble.nvim",
    cmd = "Trouble",
    opts = {},
  },
  {
    "folke/persistence.nvim",
    event = "BufReadPre",
    opts = { need = 1 },
  },
  {
    "stevearc/overseer.nvim",
    cmd = { "OverseerRun", "OverseerToggle", "OverseerTaskAction" },
    opts = {},
  },
  {
    "akinsho/toggleterm.nvim",
    cmd = { "ToggleTerm", "TermSelect" },
    opts = {
      shade_terminals = false,
      persist_size = true,
      persist_mode = true,
      float_opts = { border = "rounded" },
    },
  },
}
