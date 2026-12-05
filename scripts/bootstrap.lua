local function lock_check()
  local manager = require "lazy.core.config"
  local git = require "lazy.manage.git"
  local lock = vim.json.decode(table.concat(vim.fn.readfile(manager.options.lockfile), "\n"))
  local failures = {}
  for name, plugin in pairs(manager.plugins) do
    local actual = git.info(plugin.dir, true)
    if not lock[name] or not actual or lock[name].commit ~= actual.commit then table.insert(failures, name) end
  end
  assert(#failures == 0, "Plugin revisions differ from the lock: " .. table.concat(failures, ", "))
  print(("Verified %d plugin revisions"):format(vim.tbl_count(manager.plugins)))
end

local function parsers()
  assert(vim.fn.executable "tree-sitter" == 1, "Install the tree-sitter CLI (see docs/DEPENDENCIES.md)")
  local names = {
    "bash",
    "c",
    "cmake",
    "cpp",
    "dockerfile",
    "git_config",
    "gitcommit",
    "bibtex",
    "json",
    "latex",
    "lua",
    "make",
    "markdown",
    "markdown_inline",
    "python",
    "query",
    "robot",
    "toml",
    "vim",
    "vimdoc",
    "yaml",
  }
  require("nvim-treesitter").install(names):wait(300000)
  local missing = {}
  for _, name in ipairs(names) do
    if not pcall(vim.treesitter.language.add, name) then table.insert(missing, name) end
  end
  assert(#missing == 0, "Missing parsers: " .. table.concat(missing, ", "))
  print(("Verified %d Tree-sitter parsers"):format(#names))
end

local function tools()
  require "mason"
  local packages = {
    clangd = "clangd",
    ["clang-format"] = "clang-format",
    basedpyright = "basedpyright-langserver",
    ruff = "ruff",
    robotcode = "robotcode",
    neocmakelsp = "neocmakelsp",
    cmakelang = "cmake-format",
    checkmake = "checkmake",
    ["dockerfile-language-server"] = "docker-langserver",
    hadolint = "hadolint",
    ["yaml-language-server"] = "yaml-language-server",
    yamllint = "yamllint",
    actionlint = "actionlint",
    ["bash-language-server"] = "bash-language-server",
    shellcheck = "shellcheck",
    shfmt = "shfmt",
    ["lua-language-server"] = "lua-language-server",
    stylua = "stylua",
    ["json-lsp"] = "vscode-json-language-server",
    taplo = "taplo",
    marksman = "marksman",
    texlab = "texlab",
    ["tex-fmt"] = "tex-fmt",
    prettier = "prettier",
    debugpy = "debugpy-adapter",
  }
  local missing = {}
  for package, binary in pairs(packages) do
    if vim.fn.executable(binary) == 0 then table.insert(missing, package) end
  end
  table.sort(missing)
  if #missing > 0 then
    vim.api.nvim_cmd({ cmd = "MasonInstall", args = vim.list_extend({ "--quiet" }, missing) }, {})
  end
  print(("Checked %d development tools"):format(vim.tbl_count(packages)))
end

local ok, failure = pcall(function()
  local mode = vim.env.NVIM_IDE_BOOTSTRAP_MODE
  lock_check()
  if mode == "parsers" or mode == "all" then parsers() end
  if mode == "tools" or mode == "all" then tools() end
end)
if not ok then
  vim.api.nvim_err_writeln(tostring(failure))
  vim.cmd.cquit(1)
end
