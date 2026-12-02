local M = {}
local env = require "languages.env"
local project = require "core.project"
local warned

local function root_for(buf)
  return vim.fs.root(buf, { { "robot.toml", ".robot.toml", "robot.yaml", "robot.yml" } })
    or env.venv_root(buf)
    or project.root(buf, { { "pyproject.toml", "Pipfile", ".nvim-ide.json" }, ".git" })
end

local function command(root)
  local python = env.venv_python(root)
  if python then
    local local_server = vim.fs.joinpath(vim.fs.dirname(python), "robotcode")
    if vim.fn.executable(local_server) == 1 then return local_server end
  end
  local fallback = vim.fn.exepath "robotcode"
  if fallback ~= "" then return fallback, python end
end

local function project_pythonpath(python, root)
  local result = vim
    .system({
      python,
      "-I",
      "-c",
      "import os, sysconfig; print(os.pathsep.join(dict.fromkeys(sysconfig.get_path(k) for k in ('purelib', 'platlib'))))",
    }, { cwd = root, text = true })
    :wait(2000)
  local paths = vim.trim(result.stdout or "")
  if result.code ~= 0 or paths == "" then return end
  if vim.env.PYTHONPATH and vim.env.PYTHONPATH ~= "" then paths = paths .. ":" .. vim.env.PYTHONPATH end
  return paths
end

function M.lsp_config()
  return {
    filetypes = { "robot" },
    get_language_id = function() return "robotframework" end,
    root_dir = function(buf, start)
      local root = root_for(buf)
      if command(root) then
        start(root)
      elseif not warned then
        warned = true
        vim.schedule(
          function()
            vim.notify(
              "Install RobotCode with :MasonInstall robotcode or robotcode[languageserver] in the project environment",
              vim.log.levels.WARN
            )
          end
        )
      end
    end,
    cmd = function(dispatchers, config)
      local server, python = command(config.root_dir)
      local options = { cwd = config.root_dir }
      if python then
        local pythonpath = project_pythonpath(python, config.root_dir)
        if pythonpath then options.env = { PYTHONPATH = pythonpath } end
      end
      return vim.lsp.rpc.start({ server, "language-server", "--stdio" }, dispatchers, options)
    end,
    settings = {
      robotcode = {
        robocop = { enabled = false },
        workspace = {
          excludePatterns = {
            ".env/",
            ".venv/",
            "venv/",
            ".hatch/",
            "node_modules/",
            ".pytest_cache/",
            "__pycache__/",
            ".mypy_cache/",
            ".robotcode_cache/",
          },
        },
      },
    },
    on_init = function(client)
      local settings = project.settings(client.root_dir).robot
      if type(settings) ~= "table" or settings.robocop ~= true then return end
      client.settings = vim.tbl_deep_extend("force", client.settings, { robotcode = { robocop = { enabled = true } } })
      client:notify("workspace/didChangeConfiguration", { settings = client.settings })
    end,
  }
end

return M
