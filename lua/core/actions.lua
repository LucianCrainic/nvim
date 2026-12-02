local M = {}
local keys = require "core.keys"
local project = require "core.project"

local function save_session()
  local api = require "persistence"
  if
    not vim.iter(vim.api.nvim_list_bufs()):any(
      function(buf) return vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" end
    )
  then
    return
  end
  api.save()
end

local function open_project(root)
  if not root or root == "" then return end
  root = vim.fn.fnamemodify(root, ":p")
  if vim.fn.isdirectory(root) == 0 then
    vim.notify("Project directory does not exist: " .. root, vim.log.levels.WARN)
    return
  end
  if root ~= vim.fn.fnamemodify(vim.fn.getcwd(), ":p") then save_session() end
  vim.cmd.enew()
  vim.api.nvim_set_current_dir(root)
  project.record(root)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<leader>ff", true, false, true), "m", false)
end

local function find_files()
  local telescope = require "telescope.builtin"
  local root = project.root()
  if
    vim.fn.executable "rg" == 0
    and vim.fn.executable "fd" == 0
    and vim.fn.executable "fdfind" == 0
    and vim.fs.root(root, ".git")
  then
    telescope.git_files { cwd = root, show_untracked = true }
    return
  end
  telescope.find_files { cwd = root }
end

local function search_project()
  if vim.fn.executable "rg" == 0 then
    return vim.notify("Project text search needs ripgrep. Install rg and retry.", vim.log.levels.WARN)
  end
  require("telescope.builtin").live_grep { cwd = project.root() }
end

local function show_projects()
  local items = project.recent()
  local cwd = vim.fn.getcwd()
  if not vim.tbl_contains(items, cwd) then table.insert(items, 1, cwd) end
  vim.ui.select(
    items,
    { prompt = "Open project", format_item = function(path) return vim.fn.fnamemodify(path, ":~") end },
    open_project
  )
end

local function restore_project()
  local cwd = vim.fn.getcwd()
  local root = project.root()
  vim.api.nvim_set_current_dir(root)
  local api = require "persistence"
  if vim.fn.filereadable(api.current()) == 1 or vim.fn.filereadable(api.current { branch = false }) == 1 then
    api.load()
  else
    vim.api.nvim_set_current_dir(cwd)
    vim.notify("No saved session for " .. root)
  end
end

local function quickfix()
  if vim.fn.getqflist({ winid = 0 }).winid ~= 0 then
    vim.cmd.cclose()
  else
    vim.cmd.copen()
  end
end

function M.setup()
  local directories = vim.api.nvim_create_augroup("IdeDirectoryExplorer", { clear = true })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = directories,
    callback = function(event)
      local path = vim.api.nvim_buf_get_name(event.buf)
      if path == "" or vim.bo[event.buf].buftype ~= "" or vim.fn.isdirectory(path) == 0 then return end
      vim.schedule(function()
        if event.buf ~= vim.api.nvim_get_current_buf() then return end
        vim.cmd.enew()
        vim.api.nvim_buf_delete(event.buf, { force = false })
        vim.api.nvim_set_current_dir(path)
        require("neo-tree.command").execute { source = "filesystem", action = "focus", dir = path }
      end)
    end,
  })
  local map = keys.map
  map("n", "<Esc>", "<cmd>nohlsearch<CR>", "Clear search highlighting")
  map("n", "<leader>aa", "<cmd>Alpha<CR>", "Open dashboard")
  map("n", "<leader>an", "<cmd>enew<CR>", "New file")
  map(
    "n",
    "<leader>ac",
    function() vim.cmd.edit(vim.fn.fnameescape(vim.fn.stdpath "config" .. "/init.lua")) end,
    "Edit Neovim configuration"
  )
  map("n", "<leader>ap", "<cmd>Lazy<CR>", "Manage plugins")
  map("n", "<leader>am", "<cmd>Mason<CR>", "Manage language tools")
  map("n", "<leader>ah", "<cmd>checkhealth<CR>", "Check Neovim health")

  map("n", "<leader>ff", find_files, "Find project files")
  map("n", "<leader>fr", function() require("telescope.builtin").oldfiles() end, "Find recent files")
  map("n", "<leader>sg", search_project, "Search project text")
  map("n", "<leader>sd", function()
    if vim.fn.executable "rg" == 0 then return search_project() end
    vim.ui.input({ prompt = "Search directory: ", default = project.root() .. "/", completion = "dir" }, function(path)
      if not path or path == "" then return end
      path = vim.fn.fnamemodify(path, ":p")
      if vim.fn.isdirectory(path) == 1 then
        require("telescope.builtin").live_grep { cwd = path }
      else
        vim.notify("Search directory does not exist: " .. path, vim.log.levels.WARN)
      end
    end)
  end, "Search text within a chosen directory")
  map(
    "n",
    "<leader>ee",
    function() require("neo-tree.command").execute { source = "filesystem", toggle = true, dir = project.root() } end,
    "Toggle project file explorer"
  )

  map("n", "<leader>hh", function() require("telescope.builtin").help_tags() end, "Search help")
  map("n", "<leader>hk", function() require("telescope.builtin").keymaps() end, "Search shortcuts")
  map("n", "<leader>hm", "<cmd>WhichKey<CR>", "Show shortcut menu")
  map("n", "<leader>ha", "<cmd>IdeKeyAudit<CR>", "Audit shortcut registration")

  map("n", "<leader>pp", show_projects, "Open recent project")
  map(
    "n",
    "<leader>pd",
    function()
      vim.ui.input(
        { prompt = "Project directory: ", default = vim.fn.getcwd() .. "/", completion = "dir" },
        open_project
      )
    end,
    "Open directory as project"
  )
  map("n", "<leader>pr", function()
    vim.api.nvim_set_current_dir(project.root())
    vim.notify(vim.fn.getcwd())
  end, "Set working directory to project root")

  map("n", "<leader>qq", "<cmd>qa<CR>", "Quit Neovim")
  map("n", "<leader>qw", "<cmd>quit<CR>", "Quit current window")
  map("n", "<leader>qs", save_session, "Save current session")
  map("n", "<leader>qr", restore_project, "Restore project session")
  map("n", "<leader>ql", function()
    local api = require "persistence"
    if api.last() then
      api.load { last = true }
    else
      vim.notify "No saved sessions"
    end
  end, "Restore previous session")
  map("n", "<leader>qp", function() require("persistence").select() end, "Choose saved session")
  map("n", "<leader>qd", function() require("persistence").stop() end, "Disable session saving for this run")

  map("n", "<leader>ww", "<cmd>write<CR>", "Save buffer")
  map("n", "<leader>wW", "<cmd>wall<CR>", "Save all buffers")
  map("n", "<leader>ws", "<cmd>split<CR>", "Split horizontally")
  map("n", "<leader>wv", "<cmd>vsplit<CR>", "Split vertically")
  map("n", "<leader>wc", "<cmd>close<CR>", "Close window")
  map("n", "<leader>wo", "<cmd>only<CR>", "Keep only current window")
  map("n", "<leader>w=", "<C-w>=", "Balance windows")
  map("n", "<leader>wt", "<cmd>tabnew<CR>", "New tabpage")
  map("n", "<leader>wn", "<cmd>tabnext<CR>", "Next tabpage")
  map("n", "<leader>wp", "<cmd>tabprevious<CR>", "Previous tabpage")
  map("n", "<leader>wq", "<cmd>tabclose<CR>", "Close tabpage")
  for key, direction in pairs { h = "left", j = "below", k = "above", l = "right" } do
    map("n", "<C-" .. key .. ">", "<C-w>" .. key, "Focus window " .. direction)
    map("n", "<leader>w" .. key, "<C-w>" .. key, "Focus window " .. direction)
  end

  map("n", "<leader>xx", "<cmd>Trouble diagnostics toggle<CR>", "Workspace diagnostics")
  map("n", "<leader>xb", "<cmd>Trouble diagnostics toggle filter.buf=0<CR>", "Buffer diagnostics")
  map("n", "<leader>xf", vim.diagnostic.open_float, "Show line diagnostics")
  map("n", "<leader>xl", vim.diagnostic.setloclist, "Send diagnostics to location list")
  map("n", "<leader>xq", quickfix, "Toggle quickfix list")
  map("n", "<leader>xn", "<cmd>cnext<CR>", "Next quickfix item")
  map("n", "<leader>xp", "<cmd>cprevious<CR>", "Previous quickfix item")
  map("n", "<leader>xm", "<cmd>messages<CR>", "View messages")

  vim.api.nvim_create_user_command("IdeKeyAudit", function()
    local issues = keys.audit()
    if #issues > 0 then error(table.concat(issues, "\n")) end
    vim.notify "Shortcut audit passed"
  end, {})
  vim.api.nvim_create_user_command(
    "IdeKeyDocs",
    function() keys.write_reference(vim.fn.stdpath "config" .. "/docs/KEYMAPS.md") end,
    {}
  )
end

return M
