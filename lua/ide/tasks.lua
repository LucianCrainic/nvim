local M = {}
local project = require "core.project"
local env = require "languages.env"
local selected_types = {}

local function warn(message) vim.notify(message, vim.log.levels.WARN) end

local function start(label, root, cmd, opts)
  opts = opts or {}
  local executable = env.executable(root, cmd[1])
  if not executable then
    return warn(("Executable %s is missing. Check the project environment or the dependency guide."):format(cmd[1]))
  end
  local task = require("overseer").new_task {
    name = label,
    cmd = executable,
    args = vim.list_slice(cmd, 2),
    cwd = root,
    components = {
      {
        "on_output_quickfix",
        errorformat = opts.errorformat or vim.o.errorformat,
        open_on_exit = opts.open_quickfix or "failure",
        tail = false,
      },
      "default",
    },
  }
  task:start()
  return task
end

local function table_setting(settings, name) return type(settings[name]) == "table" and settings[name] or {} end

local function string_list(items)
  if
    type(items) == "table"
    and vim.islist(items)
    and vim.iter(items):all(function(item) return type(item) == "string" end)
  then
    return items
  end
  return {}
end

local cmake_markers = { { "CMakePresets.json", "CMakeUserPresets.json" }, "CMakeLists.txt" }
local make_markers = { { "GNUmakefile", "makefile", "Makefile" } }
local python_markers = { { "pytest.ini", "pyproject.toml", "setup.cfg", "tox.ini" }, ".nvim-ide.json", ".git" }
local robot_markers = { { "robot.toml", "robot.yaml", "robot.yml", "pyproject.toml" }, ".nvim-ide.json", ".git" }

local function build_root()
  local root = project.root()
  if vim.uv.fs_stat(vim.fs.joinpath(root, "CMakeLists.txt")) then return root end
  return project.root(0, cmake_markers)
end

local function cmake_context(opts)
  opts = opts or {}
  local root = opts.root or build_root()
  local settings = table_setting(project.settings(root), "cmake")
  local dir = opts.build_dir
      and vim.fn.fnamemodify(
        vim.startswith(opts.build_dir, "/") and opts.build_dir or vim.fs.joinpath(root, opts.build_dir),
        ":p"
      )
    or project.build_directory(root)
  local build_type = opts.build_type or selected_types[root] or settings.build_type or "Debug"
  return root, dir, build_type, settings
end

function M.configure(opts)
  local root, dir, build_type, settings = cmake_context(opts)
  if not vim.uv.fs_stat(vim.fs.joinpath(root, "CMakeLists.txt")) then return warn("No CMakeLists.txt at " .. root) end
  local args = { "cmake" }
  if type(settings.configure_preset) == "string" then
    vim.list_extend(args, { "--preset", settings.configure_preset })
  else
    table.insert(args, "-DCMAKE_BUILD_TYPE=" .. build_type)
  end
  vim.list_extend(args, { "-S", root, "-B", dir, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" })
  vim.list_extend(args, string_list(settings.configure_args))
  return start("CMake configure", root, args)
end

function M.make(target)
  local root = project.root(0, make_markers)
  if not vim.iter(make_markers[1]):any(function(name) return vim.uv.fs_stat(vim.fs.joinpath(root, name)) end) then
    return warn "Could not find a Makefile"
  end
  local settings = table_setting(project.settings(root), "make")
  local args = vim.list_extend({ "make" }, string_list(settings.args))
  if target and target ~= "" then table.insert(args, target) end
  return start("Make" .. (target and " " .. target or ""), root, args)
end

local function start_cmake_build(root, dir, build_type, target)
  local args = { "cmake", "--build", dir, "--config", build_type, "--parallel" }
  if target and target ~= "" then vim.list_extend(args, { "--target", target }) end
  return start("CMake build" .. (target and " " .. target or ""), root, args)
end

function M.build(opts)
  opts = opts or {}
  local root, dir, build_type = cmake_context(opts)
  if not vim.uv.fs_stat(vim.fs.joinpath(root, "CMakeLists.txt")) then return M.make(opts.target) end
  if not vim.uv.fs_stat(vim.fs.joinpath(dir, "CMakeCache.txt")) then
    local config = M.configure(opts)
    if config then
      config:subscribe("on_complete", function(_, status)
        if status == "SUCCESS" then
          vim.schedule(function() start_cmake_build(root, dir, build_type, opts.target) end)
        end
      end)
    end
    return config
  end
  return start_cmake_build(root, dir, build_type, opts.target)
end

function M.ctest(opts)
  local root, dir, build_type = cmake_context(opts)
  if not vim.uv.fs_stat(vim.fs.joinpath(dir, "CTestTestfile.cmake")) then
    return warn("No CTest tests in " .. dir .. ". Configure and build the project first.")
  end
  local args = { "ctest", "--test-dir", dir, "-C", build_type, "--output-on-failure" }
  if opts and opts.pattern and opts.pattern ~= "" then vim.list_extend(args, { "-R", opts.pattern }) end
  return start("CTest", root, args)
end

function M.run_executable(program, args)
  local root = build_root()
  if not program or program == "" then return end
  if not vim.startswith(program, "/") and program:find("/", 1, true) then program = vim.fs.joinpath(root, program) end
  return start("Run " .. vim.fs.basename(program), root, vim.list_extend({ program }, string_list(args)))
end

local function saved_buffer()
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" or vim.bo.modified or vim.fn.filereadable(path) == 0 then
    warn "Save the current source file before running tests"
    return
  end
  return path
end

local function pytest_name()
  local ok, node = pcall(vim.treesitter.get_node)
  if not ok then return end
  local names = {}
  while node do
    if node:type() == "function_definition" or node:type() == "class_definition" then
      local name_node = node:field("name")[1]
      local name = name_node and vim.treesitter.get_node_text(name_node, 0)
      if name and (name:match "^test" or name:match "^Test") then table.insert(names, 1, name) end
    end
    node = node:parent()
  end
  if names[#names] and names[#names]:match "^test" then return table.concat(names, "::") end
end

function M.pytest(scope)
  local file = scope ~= "project" and saved_buffer()
  if scope ~= "project" and not file then return end
  local root = project.root(0, python_markers)
  local python = env.python(root)
  if not python then return warn("Python is unavailable for " .. root) end
  local settings = table_setting(project.settings(root), "pytest")
  local args = vim.list_extend({ python, "-m", "pytest" }, string_list(settings.args))
  if scope == "nearest" then
    local node = pytest_name()
    if not node then return warn "Place the cursor inside a pytest test" end
    table.insert(args, file .. "::" .. node)
  elseif file then
    table.insert(args, file)
  end
  return start("Pytest " .. scope, root, args)
end

function M.robot_test_name(buf, row)
  local lines = vim.api.nvim_buf_get_lines(buf or 0, 0, row or vim.api.nvim_win_get_cursor(0)[1], false)
  local nearest
  for index = #lines, 1, -1 do
    local line = lines[index]
    local first = line:match "^|%s*(.-)%s*|" or line:match "^(%S.-)%s%s+" or line
    local section = first:match "^%s*%*%*%*%s*(.-)%s*%*%*%*%s*$"
    if section then return vim.tbl_contains({ "test cases", "tasks" }, section:lower()) and nearest or nil end
    if not nearest and first:match "^[^%s#%[|]" and first ~= "..." then nearest = vim.trim(first) end
  end
end

-- Artifact paths printed by the latest Robot run, by project root and by task.
local robot_artifacts, task_artifacts = {}, {}
local artifact_files = { output = "output.xml", log = "log.html", report = "report.html" }

-- Robot and RobotCode finish with lines such as `Log:     /abs/path/log.html`.
local function track_artifacts(task, root)
  task:subscribe("on_start", function() task_artifacts[task.id] = {} end)
  task_artifacts[task.id] = {}
  task:subscribe("on_output_lines", function(_, lines)
    for _, line in ipairs(lines) do
      -- In a terminal, Robot wraps paths in OSC 8 hyperlinks (ESC ] 8 ;; url ESC \)
      -- and colours, so strip OSC and CSI escapes before reading the path.
      local text = line:gsub("\27%].-\27\\", ""):gsub("\27%].-\7", ""):gsub("\27%[[%d;?]*%a", ""):gsub("\r", "")
      local kind, path = text:match "^(%a+):%s+(/.-)%s*$"
      kind = kind and kind:lower()
      if artifact_files[kind] then
        task_artifacts[task.id][kind] = path
        robot_artifacts[root] = robot_artifacts[root] or {}
        robot_artifacts[root][kind] = path
      end
    end
  end)
end

-- Before any run this session, look where Robot would have written: robot.toml's
-- output-dir when set, otherwise the directory the runner starts in.
local function default_artifact(root, kind)
  local dir = root
  local config = vim.fs.joinpath(root, "robot.toml")
  if vim.fn.filereadable(config) == 1 then
    for _, line in ipairs(vim.fn.readfile(config)) do
      if line:match "^%s*%[" then break end -- Only top-level keys, not profiles.
      local configured = line:match "^%s*output%-dir%s*=%s*[\"']([^\"']+)[\"']"
      if configured then
        dir = vim.startswith(configured, "/") and configured or vim.fs.joinpath(root, configured)
        break
      end
    end
  end
  local path = vim.fs.joinpath(dir, artifact_files[kind])
  if vim.uv.fs_stat(path) then return path end
end

local function open_artifact(path)
  if path:match "%.html$" then
    local _, err = vim.ui.open(path)
    if err then warn(err) end
  else
    vim.cmd.edit(vim.fn.fnameescape(path))
  end
end

function M.robot(scope, opts)
  opts = opts or {}
  local file = scope ~= "project" and saved_buffer()
  if scope ~= "project" and not file then return end
  local root = project.root(0, robot_markers)
  local python = env.python(root)
  if not python then return warn("Python is unavailable for " .. root) end
  local settings = table_setting(project.settings(root), "robot")
  local python_bin = vim.fs.dirname(python)
  local robotcode = vim.fs.joinpath(python_bin, "robotcode")
  if vim.fn.executable(robotcode) ~= 1 then
    local virtualenv = vim.uv.fs_stat(vim.fs.joinpath(vim.fs.dirname(python_bin), "pyvenv.cfg"))
    robotcode = not virtualenv and env.executable(root, "robotcode") or nil
  end
  local args = { python, "-m", "robot" }
  if robotcode then
    args = { robotcode }
    if type(settings.config) == "string" then vim.list_extend(args, { "-c", settings.config }) end
    if type(settings.profile) == "string" then vim.list_extend(args, { "-p", settings.profile }) end
    table.insert(args, "run")
  elseif settings.profile or settings.config then
    return warn "Install RobotCode in the project environment to run its configured profiles"
  end
  vim.list_extend(args, string_list(settings.args))
  local argumentfile = opts.argumentfile or settings.argumentfile
  if type(argumentfile) == "string" and argumentfile ~= "" then
    vim.list_extend(args, { "--argumentfile", argumentfile })
  end
  if scope == "nearest" then
    local name = M.robot_test_name()
    if not name then return warn "Place the cursor inside a Robot test case or task" end
    vim.list_extend(args, { "--test", name })
  end
  table.insert(args, file or (type(settings.suite) == "string" and settings.suite or root))
  local label = scope == "nearest" and ("Robot: " .. args[#args - 1]) or ("Robot: " .. vim.fs.basename(args[#args]))
  -- The output panel already shows failures, so keep the quickfix list closed.
  local task = start(label, root, args, { open_quickfix = "never" })
  if not task then return end
  track_artifacts(task, root)
  require("ide.test_panel").show(task, {
    keys = {
      {
        "o",
        function()
          local path = task_artifacts[task.id].log
          if path and vim.uv.fs_stat(path) then return open_artifact(path) end
          warn(task:is_running() and "The Robot log is written when the run finishes" or "This run produced no log")
        end,
        "Open Robot log",
        hint = "o log",
      },
    },
  })
  return task
end

local function open_robot(kind)
  local root = project.root(0, robot_markers)
  local path = (robot_artifacts[root] or {})[kind]
  if not (path and vim.uv.fs_stat(path)) then path = default_artifact(root, kind) end
  if not path then return warn("Run a Robot test to generate " .. artifact_files[kind]) end
  open_artifact(path)
end

local function run_test(scope)
  local ft = vim.bo.filetype
  if ft == "robot" or ft == "robotframework" then return M.robot(scope) end
  if ft == "python" then return M.pytest(scope) end
  if scope == "project" then return M.ctest() end
  warn "Nearest and file test actions are available in Python and Robot buffers"
end

local function select_directory(path)
  if not path or path == "" then return end
  local root = build_root()
  project.set_build_directory(root, path)
  if #vim.lsp.get_clients { name = "clangd" } > 0 then
    vim.lsp.enable("clangd", false)
    vim.schedule(function() vim.lsp.enable "clangd" end)
  end
  vim.notify("CMake build directory: " .. project.build_directory(root))
end

function M.validate()
  local file = saved_buffer()
  if not file then return end
  local name = vim.fs.basename(file)
  local root = project.root()
  if vim.bo.filetype == "dockerfile" then return start("Dockerfile lint", root, { "hadolint", file }) end
  if file:match "/%.github/workflows/[^/]+%.ya?ml$" then
    return start("GitHub Actions validation", root, { "actionlint", "-no-color", file })
  end
  if
    name:match "^compose%.ya?ml$"
    or name:match "^compose%..+%.ya?ml$"
    or name:match "^docker%-compose%.ya?ml$"
    or name:match "^docker%-compose%..+%.ya?ml$"
  then
    return start("Docker Compose validation", root, { "docker", "compose", "-f", file, "config", "--quiet" })
  end
  if vim.bo.filetype == "yaml" or vim.startswith(vim.bo.filetype, "yaml.") then
    return start("YAML lint", root, { "yamllint", "-f", "parsable", file })
  end
  warn "Validation is available for Dockerfiles, Compose, workflows and YAML buffers"
end

local function project_tasks()
  local root = project.root()
  local tasks = table_setting(project.settings(root), "tasks")
  vim.ui.select(vim.fn.sort(vim.tbl_keys(tasks)), { prompt = "Project task" }, function(name)
    if not name then return end
    local argv = string_list(tasks[name])
    if #argv == 0 then return warn("Task " .. name .. " must be a nonempty array of arguments") end
    start(name, root, argv)
  end)
end

function M.setup()
  local map = require("core.keys").map
  map("n", "<leader>mb", function() M.build() end, "Build project")
  map("n", "<leader>mc", function() M.configure() end, "Configure CMake and export compile database")
  map("n", "<leader>mk", function() M.build { target = "clean" } end, "Clean project through its build tool")
  map("n", "<leader>md", function()
    local _, dir = cmake_context()
    vim.ui.input({ prompt = "CMake build directory: ", default = dir, completion = "dir" }, select_directory)
  end, "Select CMake and clangd build directory")
  map("n", "<leader>mt", function()
    local root = build_root()
    vim.ui.select(
      { "Debug", "Release", "RelWithDebInfo", "MinSizeRel" },
      { prompt = "CMake build type" },
      function(mode)
        if mode then
          selected_types[root] = mode
          M.configure { root = root }
        end
      end
    )
  end, "Select and configure CMake build type")
  map("n", "<leader>mM", function() vim.ui.input({ prompt = "Make target: " }, M.make) end, "Run a Make target")
  map("n", "<leader>mT", function()
    vim.ui.input({ prompt = "Build target: " }, function(target)
      if target then M.build { target = target } end
    end)
  end, "Build a named target")
  map("n", "<leader>mr", function()
    local _, dir = cmake_context()
    vim.ui.input({ prompt = "Executable: ", default = dir .. "/", completion = "file" }, M.run_executable)
  end, "Run an executable")
  map("n", "<leader>mo", "<cmd>OverseerToggle<CR>", "Toggle task output panel")
  map("n", "<leader>ma", "<cmd>OverseerRun<CR>", "Choose detected build task")
  map("n", "<leader>mp", project_tasks, "Run a configured project task")
  map("n", "<leader>mv", M.validate, "Validate Dockerfile, Compose, workflow or YAML")
  map("n", "<leader>mj", "<cmd>OverseerTaskAction<CR>", "Manage latest task")

  map("n", "<leader>tt", function() run_test "nearest" end, "Run nearest Python or Robot test")
  map("n", "<leader>tf", function() run_test "file" end, "Run tests in current file")
  map("n", "<leader>tp", function() run_test "project" end, "Run project tests")
  map("n", "<leader>tc", function() M.ctest() end, "Run CTest")
  map("n", "<leader>tv", function() require("ide.test_panel").toggle() end, "Toggle test output panel")
  map("n", "<leader>tC", function()
    vim.ui.input({ prompt = "CTest name regex: " }, function(pattern)
      if pattern then M.ctest { pattern = pattern } end
    end)
  end, "Run matching CTest tests")
  local ft = { ft = { "robot", "robotframework" } }
  map("n", "<leader>ta", function()
    vim.ui.input({ prompt = "Robot argument file: ", completion = "file" }, function(path)
      if path and path ~= "" then M.robot("file", { argumentfile = path }) end
    end)
  end, "Run Robot suite with an argument file", ft)
  map("n", "<leader>tl", function() open_robot "log" end, "Open latest Robot log", ft)
  map("n", "<leader>tr", function() open_robot "report" end, "Open latest Robot report", ft)
  map("n", "<leader>to", function() open_robot "output" end, "Open latest Robot XML output", ft)
end

return M
