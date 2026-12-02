local M = {}

local function project_root()
  local ok, root = pcall(function() return require("core.project").root(0) end)
  if ok and type(root) == "string" and root ~= "" then return root end
  return vim.fn.getcwd()
end

local function ensure_rg()
  if vim.fn.executable "rg" == 1 then return true end
  vim.notify("Project text search needs ripgrep (rg). Install ripgrep and retry.", vim.log.levels.ERROR)
  return false
end

function M.setup()
  local telescope = require "telescope"
  telescope.setup {
    defaults = {
      cwd = nil,
      prompt_prefix = "   ",
      selection_caret = "❯ ",
      path_display = { "truncate" },
      sorting_strategy = "ascending",
      layout_strategy = "horizontal",
      layout_config = { horizontal = { prompt_position = "top", preview_width = 0.55 }, width = 0.88, height = 0.82 },
      winblend = 0,
      mappings = {
        i = { ["<C-u>"] = false, ["<C-d>"] = false },
      },
    },
    pickers = {
      find_files = { hidden = false },
      live_grep = { only_sort_text = true },
      current_buffer_fuzzy_find = { sorting_strategy = "ascending" },
    },
  }
  local has_fzf = pcall(telescope.load_extension, "fzf")
  if not has_fzf then
    vim.notify(
      "telescope-fzf-native is unavailable; using Telescope's Lua sorter. Install make and a C compiler for native sorting.",
      vim.log.levels.INFO
    )
  end
end

local function confirm_replacement(on_finish, file)
  local win, settled
  local function dismiss()
    settled = true
    if win and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function decide(accepted)
    if settled then return end
    dismiss()
    if accepted then
      on_finish "success"
    else
      on_finish("error", "File edit cancelled")
    end
  end

  vim.schedule(function()
    if settled then return end
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    local path = vim.fn.fnamemodify(file.path, ":~")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "Apply the previewed changes?",
      path,
      "",
      "y  Apply     n / Esc / Enter  Cancel",
    })
    vim.bo[buf].modifiable = false
    local width = math.max(1, math.min(72, vim.o.columns - 6))
    local height = math.min(8, 3 + math.ceil(vim.fn.strdisplaywidth(path) / width))
    win = vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
      col = math.max(0, math.floor((vim.o.columns - width) / 2)),
      style = "minimal",
      border = "rounded",
      title = " Replace in file ",
      title_pos = "center",
    })
    vim.wo[win].wrap = true
    local opts = { buffer = buf, nowait = true, silent = true }
    vim.keymap.set("n", "y", function() decide(true) end, vim.tbl_extend("force", opts, { desc = "Apply replacement" }))
    for _, key in ipairs { "n", "<Esc>", "<CR>", "q" } do
      vim.keymap.set(
        "n",
        key,
        function() decide(false) end,
        vim.tbl_extend("force", opts, { desc = "Cancel replacement" })
      )
    end
    vim.api.nvim_create_autocmd("WinClosed", {
      pattern = tostring(win),
      once = true,
      callback = function()
        vim.schedule(function() decide(false) end)
      end,
    })
  end)

  return function() vim.schedule(dismiss) end
end

function M.grug_far_opts() return { maxWorkers = 1, hooks = { on_before_edit_file = confirm_replacement } } end

function M.setup_keys()
  local keys = require("core.keys").map
  local root = project_root

  local function picker(name, opts)
    return function() require("telescope.builtin")[name](opts) end
  end
  keys("n", "<leader>fb", picker "buffers", "Find open buffers")
  keys("n", "<leader>sf", picker "current_buffer_fuzzy_find", "Search current file")
  keys("n", "<leader>sw", function()
    if ensure_rg() then require("telescope.builtin").grep_string { cwd = root(), search = vim.fn.expand "<cword>" } end
  end, "Search word under cursor")
  keys("x", "<leader>sw", function()
    if not ensure_rg() then return end
    local region = vim.fn.getregion(vim.fn.getpos "v", vim.fn.getpos ".", { type = vim.fn.mode() })
    local query = table.concat(region, "\n")
    if query ~= "" then
      require("telescope.builtin").grep_string {
        cwd = root(),
        search = query,
        additional_args = { "--multiline", "--fixed-strings" },
      }
    end
  end, "Search selected text")
  keys("n", "<leader>fF", function() require("telescope.builtin").git_files { cwd = root() } end, "Find Git files")
  keys(
    "n",
    "<leader>fH",
    function() require("telescope.builtin").find_files { cwd = root(), hidden = true } end,
    "Find hidden files"
  )
  keys(
    "n",
    "<leader>fI",
    function()
      require("telescope.builtin").find_files {
        cwd = root(),
        hidden = true,
        no_ignore = true,
        file_ignore_patterns = { "%.git/" },
      }
    end,
    "Find hidden and ignored files"
  )
  keys("n", "<leader>sI", function()
    if not ensure_rg() then return end
    require("telescope.builtin").live_grep {
      cwd = root(),
      additional_args = function() return { "--hidden", "--no-ignore", "--glob=!**/.git/**" } end,
    }
  end, "Search hidden and ignored files")
  keys("n", "<leader>sH", function()
    if not ensure_rg() then return end
    require("telescope.builtin").live_grep { cwd = root(), additional_args = function() return { "--hidden" } end }
  end, "Search hidden files")
  keys("n", "<leader>sD", function()
    if not ensure_rg() then return end
    local directory = vim.fn.expand "%:p:h"
    if directory == "" then directory = root() end
    require("telescope.builtin").live_grep { cwd = directory }
  end, "Search current directory")
  keys("n", "<leader>sr", function()
    local mode = vim.fn.mode()
    local opts = { prefills = { paths = root() }, visualSelectionUsage = "auto-detect" }
    if mode == "n" then opts.prefills.search = vim.fn.expand "<cword>" end
    require("grug-far").open(opts)
  end, "Search and replace project text")
  keys(
    "x",
    "<leader>sr",
    function() require("grug-far").open { prefills = { paths = root() }, visualSelectionUsage = "auto-detect" } end,
    "Search and replace selected text"
  )
  keys("n", "<leader>fh", picker "help_tags", "Search Neovim help")
  keys("n", "<leader>fk", picker "keymaps", "Search keymaps")
  keys("n", "<leader>fc", picker "command_history", "Search command history")
  keys("n", "<leader>fs", picker "search_history", "Search search history")
  keys("n", "<leader>fd", picker "diagnostics", "Search diagnostics")
  keys("n", "<leader>fm", picker "marks", "Search marks")
  keys("n", "<leader>fR", picker "registers", "Search registers")
  keys("n", "<leader>fO", picker "lsp_definitions", "Find definitions")
  keys("n", "<leader>fE", picker "lsp_references", "Find references")
  keys("n", "<leader>fM", picker "lsp_implementations", "Find implementations")
  keys("n", "<leader>fL", picker "lsp_document_symbols", "Find document symbols")
  keys("n", "<leader>fW", picker "lsp_workspace_symbols", "Find workspace symbols")
  keys("n", "<leader>ft", function()
    if vim.fn.exists ":TodoTelescope" == 2 then
      vim.cmd "TodoTelescope"
    else
      vim.notify("TODO search is available after opening a file", vim.log.levels.INFO)
    end
  end, "Find TODO comments")
  keys(
    "n",
    "<leader>fD",
    function() require("telescope.builtin").find_files { cwd = vim.fn.expand "%:p:h" } end,
    "Find files beside current file"
  )
end

return M
