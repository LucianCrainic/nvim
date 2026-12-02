return {
  {
    "mason-org/mason.nvim",
    cmd = { "Mason", "MasonInstall", "MasonUpdate" },
    opts = { PATH = "append", ui = { border = "rounded" } },
  },
  {
    "saghen/blink.cmp",
    version = "1.*",
    event = "InsertEnter",
    opts = {
      keymap = { preset = "default" },
      completion = { documentation = { auto_show = true } },
      signature = { enabled = true },
      sources = { default = { "lsp", "path", "snippets", "buffer" } },
      fuzzy = { implementation = "prefer_rust_with_warning" },
    },
  },
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    init = function()
      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("IdeRobotParser", { clear = true }),
        pattern = "TSUpdate",
        callback = function()
          -- The older grammar stops at Robot Framework's Test Tags setting.
          require("nvim-treesitter.parsers").robot.install_info.revision = "v1.5.0"
        end,
      })
    end,
  },
  {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = { "saghen/blink.cmp", "mason-org/mason.nvim" },
    config = function() require("languages.lsp").setup() end,
  },
  {
    "stevearc/conform.nvim",
    cmd = { "ConformInfo" },
    opts = {
      formatters = (function()
        local names = {
          clang_format = "clang-format",
          ruff_format = "ruff",
          cmake_format = "cmake-format",
          stylua = "stylua",
          shfmt = "shfmt",
          prettier = "prettier",
          taplo = "taplo",
          ["tex-fmt"] = "tex-fmt",
        }
        local result = {}
        for formatter, command in pairs(names) do
          local exe = command
          result[formatter] = {
            command = function(_, ctx)
              local root = require("core.project").root(ctx.buf)
              return require("languages.env").executable(root, exe) or exe
            end,
          }
        end
        return result
      end)(),
      formatters_by_ft = {
        c = { "clang_format" },
        cpp = { "clang_format" },
        python = { "ruff_format" },
        cmake = { "cmake_format" },
        lua = { "stylua" },
        sh = { "shfmt" },
        bash = { "shfmt" },
        json = { "prettier" },
        jsonc = { "prettier" },
        yaml = { "prettier" },
        markdown = { "prettier" },
        toml = { "taplo" },
        tex = { "tex-fmt" },
        plaintex = { "tex-fmt" },
      },
    },
  },
  {
    "mfussenegger/nvim-lint",
    event = { "BufReadPost", "BufNewFile" },
    config = function() require("languages.lint").setup() end,
  },
}
