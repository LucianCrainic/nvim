local M = {}
local seen, build_dirs = {}, {}
local last
local history_file = vim.fn.stdpath "state" .. "/ide-projects.json"
local markers = {
  ".nvim-ide.json",
  ".git",
  { "CMakePresets.json", "CMakeLists.txt", "pyproject.toml", "robot.toml", "Makefile", "makefile", "GNUmakefile" },
}

local function read_json(path)
  if vim.fn.filereadable(path) == 0 then return end
  local ok, value = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), "\n"))
  if ok and type(value) == "table" then return value end
end

function M.root(buf, root_markers)
  buf = buf or 0
  local cwd = vim.fn.getcwd()
  if vim.b[buf].ide_project_root and not root_markers then return vim.b[buf].ide_project_root end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" or vim.bo[buf].buftype ~= "" then return vim.fs.root(cwd, root_markers or markers) or cwd end
  return vim.fs.root(buf, root_markers or markers) or vim.fs.dirname(name) or cwd
end

function M.settings(root) return read_json(vim.fs.joinpath(root or M.root(), ".nvim-ide.json")) or {} end

function M.build_directory(root)
  local cmake = M.settings(root).cmake
  local configured = type(cmake) == "table" and cmake.build_dir
  local dir = build_dirs[root] or (type(configured) == "string" and configured) or "build"
  if not vim.startswith(dir, "/") then dir = vim.fs.joinpath(root, dir) end
  return vim.fs.normalize(dir)
end

function M.set_build_directory(root, path) build_dirs[root] = path end

function M.record(root)
  root = vim.fs.normalize(root)
  if last == root then return end
  last = root
  for i, path in ipairs(seen) do
    if path == root then
      table.remove(seen, i)
      break
    end
  end
  table.insert(seen, 1, root)
end

function M.recent()
  local result, unique = {}, {}
  for _, paths in ipairs { seen, read_json(history_file) or {} } do
    for _, path in ipairs(paths) do
      if type(path) == "string" and not unique[path] and vim.fn.isdirectory(path) == 1 then
        unique[path] = true
        table.insert(result, path)
        if #result == 40 then return result end
      end
    end
  end
  return result
end

function M.setup()
  local group = vim.api.nvim_create_augroup("IdeProjects", { clear = true })
  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function(event)
      if event.file ~= "" and vim.bo[event.buf].buftype == "" then M.record(M.root(event.buf)) end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      if #seen == 0 then return end
      vim.fn.mkdir(vim.fs.dirname(history_file), "p")
      local temporary = history_file .. "." .. vim.uv.os_getpid()
      if vim.fn.writefile({ vim.json.encode(M.recent()) }, temporary) == 0 then
        if not vim.uv.fs_rename(temporary, history_file) then vim.uv.fs_unlink(temporary) end
      end
    end,
  })
end

return M
