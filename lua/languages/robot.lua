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

-- RobotCode with the project's packages on its path, for running it outside the project environment.
function M.server(root)
  local server, python = command(root)
  if not server then return end
  local pythonpath = python and project_pythonpath(python, root)
  return server, pythonpath and { PYTHONPATH = pythonpath } or nil
end

local function imports(python, root, module)
  local code = "import importlib.util, sys; sys.exit(importlib.util.find_spec(sys.argv[1]) is None)"
  return vim.system({ python, "-c", code, module }, { cwd = root }):wait(5000).code == 0
end

-- The outermost suite directory whose __init__ file applies to a suite file.
local function initialized_suite(file)
  local top
  for dir in vim.fs.parents(file) do
    if vim.fn.glob(vim.fs.joinpath(dir, "__init__.{robot,rst,rest,txt,tsv}")) == "" then break end
    top = dir
  end
  return top
end

local parses_include = {}

-- Running a file on its own skips the Suite Setup of its parent directories. Robot 6.1
-- can start from the parent and parse just that file, so use that when it applies.
function M.file_target(file, root, buf)
  local top = initialized_suite(file)
  local python = top and env.python(root, buf)
  if not python then return file, {} end
  if parses_include[python] == nil then
    local code = "import sys, robot.version as v; sys.exit(tuple(map(int, v.VERSION.split('.')[:2])) < (6, 1))"
    parses_include[python] = vim.system({ python, "-c", code }, { cwd = root }):wait(5000).code == 0
  end
  if not parses_include[python] then return file, {} end
  return top, { "--parseinclude", (file:gsub("[%[%*%?]", "[%0]")) }
end

-- The debugged run needs an interpreter that has RobotCode. Use the project's own
-- when it does. Otherwise run Mason's, with the project's packages placed first so
-- that its Robot Framework version and libraries are the ones being debugged.
function M.debug_python(root, buf)
  local python = env.python(root, buf)
  if python and imports(python, root, "robotcode.debugger") then return python end
  local robotcode = vim.uv.fs_realpath(vim.fn.exepath "robotcode")
  local host = robotcode and vim.fs.joinpath(vim.fs.dirname(robotcode), "python")
  if not host or vim.fn.executable(host) ~= 1 then return end
  if python and imports(python, root, "robot") then return host, { PYTHONPATH = project_pythonpath(python, root) } end
  return host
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
      local server, server_env = M.server(config.root_dir)
      local options = { cwd = config.root_dir, env = server_env }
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
