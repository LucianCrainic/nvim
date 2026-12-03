local opt = vim.opt

opt.background = "dark"
opt.termguicolors = true
opt.number = true
opt.relativenumber = true
opt.cursorline = true
opt.signcolumn = "yes"
opt.mouse = "a"
opt.clipboard = "unnamedplus"
opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.smartindent = true
opt.wrap = false
opt.ignorecase = true
opt.smartcase = true
opt.splitbelow = true
opt.splitright = true
opt.scrolloff = 8
opt.sidescrolloff = 8
opt.undofile = true
opt.updatetime = 250
opt.timeoutlen = 350
opt.list = true
opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
opt.fillchars = { eob = " ", foldopen = "▾", foldclose = "▸" }
opt.laststatus = 3
opt.winborder = "rounded"
opt.foldlevel = 99
opt.foldlevelstart = 99
-- Moving across a closed fold with h, l, w, {, } and similar keys keeps it closed.
-- Jumps to a target inside a fold (search, marks, %, quickfix, tags, undo) still reveal it.
opt.foldopen = { "mark", "percent", "quickfix", "search", "tag", "undo" }
opt.sessionoptions = { "buffers", "curdir", "folds", "help", "tabpages", "winsize", "skiprtp" }
opt.completeopt = { "menu", "menuone", "noselect" }

vim.diagnostic.config {
  virtual_text = { spacing = 2, prefix = "●" },
  signs = { text = { "", "", "", "󰌵" } },
  underline = true,
  update_in_insert = false,
  severity_sort = true,
  float = { border = "rounded", source = "if_many" },
}

local group = vim.api.nvim_create_augroup("IdeEditor", { clear = true })
vim.api.nvim_create_autocmd("TextYankPost", {
  group = group,
  callback = function() vim.hl.on_yank { timeout = 180 } end,
})
