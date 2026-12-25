local M = {}
local output_id = 0

local function safe_picker_mappings(prompt_bufnr, map, disabled)
  for _, mode in ipairs { "i", "n" } do
    map(mode, "<CR>", function() require("telescope.actions").close(prompt_bufnr) end)
    for _, lhs in ipairs(disabled) do
      map(mode, lhs, function() end)
    end
  end
  return true
end

local function repo_root()
  local ok, root = pcall(function() return require("core.project").root(0) end)
  if ok and type(root) == "string" and root ~= "" then return root end
  return vim.fn.getcwd()
end

local function show_output(title, output, error_text)
  vim.schedule(function()
    output_id = output_id + 1
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, title .. " " .. output_id)
    vim.api.nvim_buf_set_lines(
      buf,
      0,
      -1,
      false,
      vim.split(output ~= "" and output or error_text, "\n", { plain = true })
    )
    vim.bo[buf].filetype = "git"
    vim.bo[buf].modifiable = false
    vim.bo[buf].bufhidden = "wipe"
    local width = math.max(1, math.min(vim.o.columns - 8, 100))
    local height = math.max(1, math.min(vim.o.lines - 8, 28))
    local win = vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = math.floor((vim.o.lines - height) / 2 - 1),
      col = math.floor((vim.o.columns - width) / 2),
      style = "minimal",
      border = "rounded",
      title = " " .. title .. " ",
      title_pos = "center",
    })
    vim.keymap.set("n", "q", function()
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    end, { buffer = buf, silent = true, desc = "Close Git output" })
    vim.keymap.set("n", "<Esc>", function()
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    end, { buffer = buf, silent = true, desc = "Close Git output" })
  end)
end

local function run_git(args, callback, cwd)
  vim.system(
    vim.list_extend({ "git" }, args),
    { cwd = cwd or repo_root(), text = true },
    function(result) callback(result) end
  )
end

function M.status()
  run_git(
    { "status", "--short", "--branch" },
    function(result) show_output("Git status", result.stdout or "", result.stderr or "Git status failed") end
  )
end

function M.commit()
  vim.ui.input({ prompt = "Commit message: " }, function(message)
    if not message or message:match "^%s*$" then return end
    run_git({ "commit", "-m", message }, function(result)
      vim.schedule(function()
        if result.code == 0 then
          vim.notify((result.stdout or "Commit created"):gsub("%s+$", ""))
        else
          vim.notify((result.stderr or result.stdout or "Git commit failed"):gsub("%s+$", ""), vim.log.levels.ERROR)
        end
      end)
    end)
  end)
end

local function confirm_reset(range)
  vim.ui.select({ "Cancel", "Reset this hunk" }, { prompt = "Discard this hunk's changes?" }, function(choice)
    if choice ~= "Reset this hunk" then return end
    if range then
      require("gitsigns").reset_hunk(range)
    else
      require("gitsigns").reset_hunk()
    end
  end)
end

function M.switch_branch()
  run_git({ "branch", "--format=%(refname:short)" }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        vim.notify((result.stderr or "Unable to list branches"):gsub("%s+$", ""), vim.log.levels.ERROR)
        return
      end
      local branches = vim.split(result.stdout or "", "\n", { trimempty = true })
      vim.ui.select(branches, { prompt = "Switch to branch" }, function(branch)
        if not branch then return end
        run_git({ "switch", "--", branch }, function(switch_result)
          vim.schedule(function()
            if switch_result.code == 0 then
              vim.notify("Switched to " .. branch)
            else
              vim.notify((switch_result.stderr or "Branch switch failed"):gsub("%s+$", ""), vim.log.levels.ERROR)
            end
          end)
        end)
      end)
    end)
  end)
end

function M.open_lazygit()
  if vim.fn.executable "lazygit" == 1 then
    vim.cmd "LazyGit"
  else
    vim.notify("lazygit is not installed; showing Git status", vim.log.levels.INFO)
    M.status()
  end
end

-- Diffview works on the repository that contains the current file, which can be nested in the project.
local function file_repository() return vim.fs.root(0, ".git") or repo_root() end

-- Opens the three-way merge view when a merge, rebase or cherry-pick has stopped on conflicts.
function M.resolve_merge()
  run_git({ "diff", "--name-only", "--diff-filter=U" }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        vim.notify(vim.trim(result.stderr or "Unable to list conflicts"), vim.log.levels.ERROR)
      elseif vim.trim(result.stdout or "") == "" then
        vim.notify "No conflicted files"
      else
        vim.cmd "DiffviewOpen"
      end
    end)
  end, file_repository())
end

-- Shows what the current branch changes relative to the remote's default branch, like a merge request.
function M.review_branch()
  run_git({ "symbolic-ref", "--short", "refs/remotes/origin/HEAD" }, function(result)
    vim.schedule(function()
      local base = vim.trim(result.stdout or "")
      if result.code == 0 and base ~= "" then return vim.cmd("DiffviewOpen " .. base .. "...HEAD") end
      vim.ui.input({ prompt = "Compare with branch: ", default = "main" }, function(branch)
        if branch and branch ~= "" then vim.cmd("DiffviewOpen " .. vim.fn.fnameescape(branch) .. "...HEAD") end
      end)
    end)
  end, file_repository())
end

function M.gitsigns()
  return {
    signs = {
      add = { text = "▎" },
      change = { text = "▎" },
      delete = { text = "" },
      topdelete = { text = "" },
      changedelete = { text = "▎" },
      untracked = { text = "┆" },
    },
    signcolumn = true,
    numhl = false,
    linehl = false,
    word_diff = false,
    current_line_blame = false,
    watch_gitdir = { enable = true, follow_files = true },
    preview_config = { border = "rounded", style = "minimal", relative = "cursor", row = 0, col = 1 },
  }
end

function M.diffview()
  return {
    enhanced_diff_hl = true,
    use_icons = true,
    view = {
      default = { layout = "diff2_horizontal", winbar_info = true },
      merge_tool = { layout = "diff3_horizontal", winbar_info = true },
      file_history = { layout = "diff2_horizontal", winbar_info = true },
    },
    file_panel = { listing_style = "tree", win_config = { position = "left", width = 34 } },
    file_history_panel = { win_config = { position = "bottom", height = 16 } },
    keymaps = {
      disable_defaults = false,
      file_panel = { ["X"] = false },
      file_history_panel = { ["X"] = false },
    },
  }
end

function M.setup_keys()
  local keys = require("core.keys").map
  keys("n", "<leader>gg", M.open_lazygit, "Open LazyGit or Git status")
  keys("n", "<leader>gs", M.status, "Show Git status")
  keys("n", "<leader>gc", M.commit, "Commit staged changes")
  keys("n", "<leader>gd", function() vim.cmd "DiffviewOpen" end, "Review working tree diff")
  keys("n", "<leader>gD", function() vim.cmd "DiffviewFileHistory %" end, "View file history")
  keys("n", "<leader>gH", function() vim.cmd "DiffviewFileHistory" end, "View repository history")
  keys("n", "<leader>gm", M.resolve_merge, "Resolve merge conflicts side by side")
  keys("n", "<leader>gM", M.review_branch, "Review branch against the default branch")
  for _, item in ipairs {
    { "o", "ResolveOurs", "Conflict: keep ours (current branch)" },
    { "t", "ResolveTheirs", "Conflict: keep theirs (incoming)" },
    { "b", "ResolveBoth", "Conflict: keep both" },
    { "n", "ResolveNone", "Conflict: keep neither" },
    { "l", "ResolveList", "List conflicts in this file" },
  } do
    keys("n", "<leader>gx" .. item[1], "<cmd>" .. item[2] .. "<CR>", item[3])
  end
  keys("n", "]x", "<cmd>ResolveNext<CR>", "Next merge conflict")
  keys("n", "[x", "<cmd>ResolvePrev<CR>", "Previous merge conflict")
  keys("n", "<leader>gb", function()
    require("telescope.builtin").git_branches {
      cwd = repo_root(),
      attach_mappings = function(prompt_bufnr, map)
        return safe_picker_mappings(prompt_bufnr, map, { "<C-d>", "<C-r>", "<C-a>", "<C-y>", "<C-t>", "<C-s>" })
      end,
    }
  end, "Search Git branches")
  keys("n", "<leader>gS", M.switch_branch, "Choose and switch Git branch")
  keys("n", "<leader>gl", function()
    require("telescope.builtin").git_commits {
      cwd = repo_root(),
      attach_mappings = function(prompt_bufnr, map)
        return safe_picker_mappings(prompt_bufnr, map, { "<C-r>m", "<C-r>s", "<C-r>h" })
      end,
    }
  end, "Search Git commits")
  keys("n", "<leader>gB", function() require("gitsigns").blame_line { full = true } end, "Blame current line")
  keys("n", "<leader>ghs", function() require("gitsigns").stage_hunk() end, "Stage hunk")
  keys(
    "x",
    "<leader>ghs",
    function() require("gitsigns").stage_hunk { vim.fn.line ".", vim.fn.line "v" } end,
    "Stage selected hunk"
  )
  keys("n", "<leader>ghr", function() confirm_reset() end, "Confirm and reset hunk")
  keys(
    "x",
    "<leader>ghr",
    function() confirm_reset { vim.fn.line ".", vim.fn.line "v" } end,
    "Confirm and reset selected hunk"
  )
  keys("n", "<leader>ghp", function() require("gitsigns").preview_hunk() end, "Preview hunk")
  keys("n", "<leader>ghb", function() require("gitsigns").blame_line { full = true } end, "Blame hunk line")
  keys("n", "]c", function()
    if vim.wo.diff then
      vim.cmd.normal { args = { "]c" }, bang = true }
    else
      require("gitsigns").nav_hunk "next"
    end
  end, "Next Git hunk")
  keys("n", "[c", function()
    if vim.wo.diff then
      vim.cmd.normal { args = { "[c" }, bang = true }
    else
      require("gitsigns").nav_hunk "prev"
    end
  end, "Previous Git hunk")
end

return M
