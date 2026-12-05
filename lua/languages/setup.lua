local M = {}
function M.setup()
  vim.filetype.add {
    extension = { robot = "robot", resource = "robot" },
    pattern = { [".*[Dd]ockerfile.*"] = "dockerfile" },
  }
  require("languages.latex").setup()
  require("languages.markdown").setup()
  require("languages.robot_syntax").setup()
  local map = require("core.keys").map
  map({ "n", "x" }, "<leader>ca", vim.lsp.buf.code_action, "Code actions")
  map("n", "<leader>cr", vim.lsp.buf.rename, "Rename symbol")
  map(
    "n",
    "<leader>cf",
    function() require("conform").format { async = true, lsp_format = "fallback" } end,
    "Format buffer"
  )
  map("n", "<leader>ci", "<cmd>ConformInfo<cr>", "Formatter information")
  map("n", "<leader>cl", function() require("lint").try_lint() end, "Run configured linters")
  map("n", "gd", vim.lsp.buf.definition, "Go to Robot keyword or variable definition", { ft = "robot" })
  -- Vim's built-in gd only searches the current file for the word; use the language server where one is configured.
  map("n", "gd", vim.lsp.buf.definition, "Go to definition", {
    ft = { "c", "cpp", "c.doxygen", "cpp.doxygen", "python", "lua", "sh", "bash", "cmake" },
  })
  map("n", "<leader>ld", vim.lsp.buf.definition, "Go to definition")
  map("n", "<leader>lD", vim.lsp.buf.declaration, "Go to declaration")
  map("n", "<leader>li", vim.lsp.buf.implementation, "Go to implementation")
  map("n", "<leader>lH", function()
    if vim.fn.exists ":LspClangdSwitchSourceHeader" == 2 then
      vim.cmd.LspClangdSwitchSourceHeader()
    else
      vim.notify("clangd is not attached to this buffer", vim.log.levels.WARN)
    end
  end, "Switch C/C++ source and header", { ft = { "c", "cpp", "c.doxygen", "cpp.doxygen" } })
  map("n", "<leader>lr", vim.lsp.buf.references, "Find references")
  map("n", "<leader>lh", vim.lsp.buf.hover, "Hover documentation")
  map("n", "<leader>lk", vim.lsp.buf.signature_help, "Signature help")
  map(
    "n",
    "<leader>lf",
    function() require("conform").format { async = true, lsp_format = "fallback" } end,
    "Format buffer"
  )
  map("n", "<leader>ls", vim.lsp.buf.document_symbol, "Document symbols")
  map("n", "<leader>lS", vim.lsp.buf.workspace_symbol, "Workspace symbols")
  map(
    "n",
    "<leader>lt",
    function() vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled { bufnr = 0 }, { bufnr = 0 }) end,
    "Toggle inlay hints"
  )
  local group = vim.api.nvim_create_augroup("IdeTreesitter", { clear = true })
  local function folds(win, buf)
    if vim.b[buf].ide_treesitter then
      vim.wo[win].foldmethod = "expr"
      vim.wo[win].foldexpr = "v:lua.vim.treesitter.foldexpr()"
      vim.wo[win].foldlevel = 99
      vim.w[win].ide_treesitter_fold = true
    elseif vim.w[win].ide_treesitter_fold then
      vim.wo[win].foldmethod = "manual"
      vim.w[win].ide_treesitter_fold = nil
    end
  end
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(event)
      local name = vim.api.nvim_buf_get_name(event.buf)
      local stat = name ~= "" and vim.uv.fs_stat(name) or nil
      vim.b[event.buf].ide_large_file = stat ~= nil and stat.size > 1024 * 1024
      if vim.b[event.buf].ide_large_file then return end
      vim.b[event.buf].ide_treesitter = pcall(vim.treesitter.start, event.buf)
      for _, win in ipairs(vim.fn.win_findbuf(event.buf)) do
        folds(win, event.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd(
    "BufWinEnter",
    { group = group, callback = function(event) folds(vim.api.nvim_get_current_win(), event.buf) end }
  )
end
return M
