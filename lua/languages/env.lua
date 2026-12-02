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

function M.venv_python(root)
  if root then
    for _, name in ipairs(venv_names) do
      local python = venv_python(vim.fs.joinpath(root, name))
      if python then return python end
    end
  end
  if vim.env.VIRTUAL_ENV then return venv_python(vim.env.VIRTUAL_ENV) end
end

function M.python(root) return M.venv_python(root) or M.executable(root, "python") or M.executable(root, "python3") end

return M
