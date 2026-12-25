local M = {}

local function executable(path) return path and vim.fn.executable(path) == 1 and path or nil end

function M.executable(root, name)
  if root then
    for _, dir in ipairs { ".venv/bin", "venv/bin", ".env/bin", "node_modules/.bin" } do
      local found = executable(vim.fs.joinpath(root, dir, name))
      if found then return found end
    end
  end
  local found = vim.fn.exepath(name)
  return found ~= "" and found or nil
end

local venv_names = { ".venv", "venv", ".env" }

local function venv_python(dir) return executable(vim.fs.joinpath(dir, "bin", "python")) end

function M.venv_root(buf)
  return vim.fs.root(buf, function(name, dir)
    if not vim.tbl_contains(venv_names, name) then return false end
    local venv = vim.fs.joinpath(dir, name)
    return vim.uv.fs_stat(vim.fs.joinpath(venv, "pyvenv.cfg")) ~= nil and venv_python(venv) ~= nil
  end)
end

local function root_venv(root)
  if not root then return end
  for _, name in ipairs(venv_names) do
    local python = venv_python(vim.fs.joinpath(root, name))
    if python then return python end
  end
end

function M.venv_python(root)
  local python = root_venv(root)
  if python then return python end
  if vim.env.VIRTUAL_ENV then return venv_python(vim.env.VIRTUAL_ENV) end
end

-- Version managers such as pyenv install shims that are executable but fail when
-- the selected version lacks the command, so run a candidate before trusting it.
local runs = {}
local function working(root, name)
  local path = M.executable(root, name)
  if not path then return end
  local id = path .. "\n" .. (root or "")
  if runs[id] == nil then
    local ok, process = pcall(vim.system, { path, "-c", "" }, { cwd = root })
    runs[id] = ok and process:wait(5000).code == 0
  end
  return runs[id] and path or nil
end

-- The interpreter for a project: its virtual environment, the nearest one above
-- the buffer, the activated one, then the first Python on PATH that starts.
function M.python(root, buf)
  local python = root_venv(root)
  if not python and buf then python = root_venv(M.venv_root(buf)) end
  return python or M.venv_python(root) or working(root, "python") or working(root, "python3")
end

-- Tests run and debug from the nearest marker. Projects without one still have a
-- root when they carry a virtual environment.
function M.test_root(buf, markers)
  return vim.fs.root(buf, markers) or M.venv_root(buf) or require("core.project").root(buf)
end

M.python_markers = { { "pytest.ini", "pyproject.toml", "setup.cfg", "tox.ini" }, ".nvim-ide.json", ".git" }
M.robot_markers = { { "robot.toml", "robot.yaml", "robot.yml", "pyproject.toml" }, ".nvim-ide.json", ".git" }

return M
