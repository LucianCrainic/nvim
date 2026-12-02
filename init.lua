if vim.fn.has "nvim-0.12" ~= 1 then error "This configuration requires Neovim 0.12 or later" end

vim.g.mapleader = " "
vim.g.maplocalleader = "\\"
vim.loader.enable()

require "core.options"
require("core.bootstrap").setup()
require("core.project").setup()
require("core.actions").setup()
require("ide.navigation").setup_keys()
require("languages.setup").setup()
require("languages.debug").setup_keys()
require("ide.tasks").setup()
require("ide.terminal").setup_keys()
