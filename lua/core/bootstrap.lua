local M = {}

local function git(args)
  local result = vim.system(vim.list_extend({ "git" }, args), { text = true }):wait()
  if result.code ~= 0 then error(vim.trim(result.stderr or result.stdout or "Git returned an error")) end
end

function M.setup()
  local data = vim.fn.stdpath "data" .. "/ide"
  local bin = data .. "/bin"
  if vim.uv.fs_stat(bin) then vim.env.PATH = (vim.env.PATH or "") .. ":" .. bin end
  local root = data .. "/lazy"
  local path = vim.env.LAZY or root .. "/lazy.nvim"
  if not vim.uv.fs_stat(path) then
    vim.fn.mkdir(root, "p")
    local temporary = assert(vim.uv.fs_mkdtemp(data .. "/bootstrap-XXXXXX"))
    local ok, err = pcall(function()
      local lockfile = vim.fn.stdpath "config" .. "/lazy-lock.json"
      local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
      git { "clone", "--filter=blob:none", "--no-checkout", "https://github.com/folke/lazy.nvim.git", temporary }
      git { "-C", temporary, "checkout", "--detach", lock["lazy.nvim"].commit }
      if not vim.uv.fs_stat(path) then
        local moved, move_error = vim.uv.fs_rename(temporary, path)
        assert(moved or vim.uv.fs_stat(path), move_error)
      end
    end)
    if vim.uv.fs_stat(temporary) then vim.fn.delete(temporary, "rf") end
    if not ok then error("Could not bootstrap lazy.nvim: " .. tostring(err)) end
  end

  vim.opt.rtp:prepend(path)
  require("lazy").setup {
    spec = { { import = "plugins" } },
    root = root,
    change_detection = { enabled = false },
    checker = { enabled = false },
    rocks = { enabled = false },
    install = { colorscheme = { "gruvbox" } },
    performance = { rtp = { disabled_plugins = { "netrwPlugin" } } },
    ui = { border = "rounded" },
  }
end

return M
