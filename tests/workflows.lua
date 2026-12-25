-- Run inside configured headless Neovim with a disposable fixture as cwd.
local checks = { pass = 0, skip = 0, fail = 0 }
local root = vim.uv.fs_realpath(vim.fn.getcwd())
local strict = vim.env.NVIM_TEST_REQUIRE_TOOLS == "1"
local wait_ms = tonumber(vim.env.NVIM_TEST_TIMEOUT) or 10000
assert(vim.v.errmsg == "", vim.v.errmsg)
assert(vim.uv.fs_stat(vim.fs.joinpath(root, "src", "arithmetic.c")), "Run in a fixture created by fixtures.py")

local function check(name, run)
  local ok, detail = xpcall(run, debug.traceback)
  if ok and type(detail) == "string" then
    checks.skip = checks.skip + 1
    io.stdout:write(("SKIP %s (%s)\n"):format(name, detail))
  elseif ok then
    checks.pass = checks.pass + 1
    io.stdout:write("PASS " .. name .. "\n")
  else
    checks.fail = checks.fail + 1
    io.stderr:write(("FAIL %s\n%s\n"):format(name, detail))
  end
  io.stdout:flush()
end

local function optional(installed, names)
  if installed then return end
  assert(not strict, "Required tool is missing: " .. names)
  return "install " .. names
end

-- Overseer wraps task output at the editor width, which would split long source paths.
vim.o.columns = 240

local function open(path)
  vim.cmd.edit { args = { vim.fs.joinpath(root, path) }, bang = true }
  return vim.api.nvim_get_current_buf()
end

local function action(lhs)
  local callback = vim.fn.maparg(lhs, "n", false, true).callback
  assert(type(callback) == "function", lhs .. " lacks a registered callback")
  return callback()
end

local function task_finished(task, expected)
  assert(task, "No task started")
  local terminal_states = { SUCCESS = true, FAILURE = true, CANCELED = true, DISPOSED = true }
  assert(
    vim.wait(wait_ms, function() return terminal_states[tostring(task.status):upper()] end, 30),
    "Task did not exit: " .. tostring(task.name) .. " " .. tostring(task.status)
  )
  assert(tostring(task.status):upper() == (expected or "SUCCESS"), vim.inspect { task.name, task.status, task.result })
  return table.concat(vim.api.nvim_buf_get_lines(task:get_bufnr(), 0, -1, false), "\n")
end

local function debug_stop(dap, launch, filename, line)
  local event, end_event
  dap.listeners.after.event_stopped.qa = function(_, body) event = body end
  dap.listeners.after.event_terminated.qa = function() end_event = true end
  local ok, err = xpcall(function()
    action "<leader>db"
    launch()
    assert(
      vim.wait(wait_ms, function()
        local session = dap.session()
        return end_event or (event and session and session.current_frame)
      end, 30),
      "Debugger did not stop"
    )
    local session = dap.session()
    assert(session and session.current_frame, "Debugger terminated before reaching the breakpoint")
    assert(event.reason == "breakpoint", vim.inspect(event))
    local frame = session.current_frame
    assert(frame.line == line and vim.endswith(frame.source.path, filename), vim.inspect(frame))
    action "<leader>dc"
    assert(vim.wait(wait_ms, function() return not dap.session() end, 30), "Debugger did not exit after Continue")
  end, debug.traceback)
  dap.listeners.after.event_stopped.qa = nil
  dap.listeners.after.event_terminated.qa = nil
  dap.clear_breakpoints()
  if dap.session() then dap.terminate() end
  assert(ok, err)
end

check("Shortcut registry audit including filetype-local maps", function()
  for _, path in ipairs {
    "src/main.cpp",
    "invalid.py",
    "robot/pass.robot",
    "robot/demo.resource",
    ".github/workflows/test.yml",
  } do
    open(path)
    local issues = require("core.keys").audit()
    assert(#issues == 0, path .. "\n" .. table.concat(issues, "\n"))
  end
  open "robot/pass.robot"
  assert(vim.fn.maparg("<leader>tt", "n", false, true).desc)
end)

check("CMake configure, native build and CTest through Overseer", function()
  local missing = optional(vim.fn.executable "cmake" == 1 and vim.fn.executable "ctest" == 1, "CMake and CTest")
  if missing then return missing end
  open "src/main.cpp"
  local const = { root = root, build_dir = "build-qa", build_type = "Debug" }
  local tasks = require "ide.tasks"
  task_finished(tasks.configure(const))
  assert(vim.uv.fs_stat(vim.fs.joinpath(root, "build-qa", "compile_commands.json")), "Missing compilation database")
  task_finished(tasks.build(const))
  task_finished(tasks.ctest(const))
  task_finished(tasks.run_executable(vim.fs.joinpath(root, "build-qa", "check_math"), {}))
end)

check("Compiler failure exposes source location through quickfix integration", function()
  local missing = optional(vim.fn.executable "cmake" == 1, "CMake")
  if missing then return missing end
  open "src/invalid.c"
  local opts = { root = root, build_dir = "build-qa", target = "should_fail" }
  local task = require("ide.tasks").build(opts)
  task_finished(task, "FAILURE")
  local output = vim.fn.getqflist()
  assert(
    vim.iter(output):any(function(item)
      local name = item.filename or (item.bufnr and vim.api.nvim_buf_get_name(item.bufnr)) or ""
      return vim.endswith(name, "invalid.c") and item.lnum == 1
    end),
    vim.inspect(task.result or output)
  )
end)

check("Make runs an explicit project target through Overseer", function()
  local missing = optional(vim.fn.executable "make" == 1, "Make")
  if missing then return missing end
  open "make-example/Makefile"
  task_finished(require("ide.tasks").make "all")
end)

check("Pytest runs nearest class method and project in its virtual environment", function()
  local env = require "languages.env"
  local python = env.python(root)
  local installed = python and vim.system({ python, "-c", "import pytest" }):wait().code == 0
  local missing = optional(installed, "pytest in fixture virtual environment")
  if missing then return missing end
  open "pytests/test_sample.py"
  vim.api.nvim_win_set_cursor(0, { 7, 12 })
  local nearest = task_finished(require("ide.tasks").pytest "nearest")
  local project = task_finished(require("ide.tasks").pytest "project")
  assert(nearest:find("1 passed", 1, true) and project:find("2 passed", 1, true), nearest .. "\n" .. project)
end)

check("Robot nearest test, explicit argument file, suite, and HTML reports", function()
  local env = require "languages.env"
  local missing =
    optional(env.executable(root, "robotcode") or env.executable(root, "robot"), "RobotCode runner or Robot Framework")
  if missing then return missing end
  local buf = open "robot/pass.robot"
  local tasks = require "ide.tasks"
  assert(tasks.robot_test_name(buf, 7) == "Uses A Resource", "Unable to select a test from a keyword line")
  assert(tasks.robot_test_name(buf, 2) == nil, "Settings section was interpreted as a test")
  vim.api.nvim_win_set_cursor(0, { 11, 0 })
  local source_win = vim.api.nvim_get_current_win()
  local nearest_task = tasks.robot("nearest", { argumentfile = "robot/arguments.txt" })
  local nearest = task_finished(nearest_task)
  assert(vim.api.nvim_get_current_win() == source_win, "Robot output panel took focus from the source window")
  local panel = vim.fn.bufwinid(nearest_task:get_bufnr())
  assert(panel ~= -1, "Robot output panel did not open")
  assert(vim.wo[panel].winbar:find("Passed", 1, true), "Robot output panel status: " .. vim.wo[panel].winbar)
  local suite_task = tasks.robot "file"
  local suite = task_finished(suite_task)
  assert(vim.fn.bufwinid(suite_task:get_bufnr()) == panel, "Robot output panel was not reused for the next run")
  local has_log_key = vim
    .iter(vim.api.nvim_buf_get_keymap(suite_task:get_bufnr(), "n"))
    :any(function(map) return map.lhs == "o" end)
  assert(has_log_key, "Robot output panel has no key to open the log")
  local opened
  local ui_open = vim.ui.open
  vim.ui.open = function(path) opened = path end
  vim.api.nvim_buf_call(suite_task:get_bufnr(), function() vim.api.nvim_feedkeys("o", "x", false) end)
  vim.ui.open = ui_open
  assert(opened and vim.endswith(opened, "/build-robot/log.html"), "Panel log key opened " .. tostring(opened))
  assert(
    nearest:find("1 test, 1 passed", 1, true) and suite:find("2 tests, 2 passed", 1, true),
    nearest .. "\n" .. suite
  )
  action "<leader>to"
  local folder = vim.fs.dirname(vim.api.nvim_buf_get_name(0))
  -- Artifacts go where RobotCode puts them: robot.toml's output-dir in the project.
  assert(
    vim.fs.normalize(folder) == vim.fs.normalize(vim.fs.joinpath(root, "build-robot")),
    "Robot artifacts were written to " .. folder
  )
  for _, name in ipairs { "output.xml", "log.html", "report.html" } do
    assert(vim.uv.fs_stat(vim.fs.joinpath(folder, name)), "Missing Robot report " .. name)
  end
end)

check("Robot output panel stops a run with Ctrl-C and keeps Normal mode", function()
  local env = require "languages.env"
  local missing =
    optional(env.executable(root, "robotcode") or env.executable(root, "robot"), "RobotCode runner or Robot Framework")
  if missing then return missing end
  local dir = vim.fs.joinpath(root, "robot_stop")
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({
    "*** Test Cases ***",
    "Slow Test",
    "    Log To Console    started",
    "    Sleep    60s",
  }, vim.fs.joinpath(dir, "slow.robot"))
  open "robot_stop/slow.robot"
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  local task = require("ide.tasks").robot "nearest"
  assert(task, "No task started")
  local buf = task:get_bufnr()
  local started = vim.wait(
    wait_ms,
    function() return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false)):find("started", 1, true) end,
    50
  )
  assert(started, "Slow Robot test did not start")
  local panel = vim.fn.bufwinid(buf)
  -- Entering Terminal mode needs the main loop, so check the guard is in place;
  -- the PTY behaviour (click or `i` returns to Normal mode) was verified by hand.
  local guard = vim.api.nvim_get_autocmds { group = "IdeTestPanel", event = "TermEnter", buffer = buf }
  assert(#guard == 1, "Panel does not keep Normal mode on TermEnter")
  vim.api.nvim_set_current_win(panel)
  vim.api.nvim_feedkeys(vim.keycode "<C-c>", "x", false)
  assert(vim.wait(wait_ms, function() return task:is_complete() end, 50), "Ctrl-C did not stop the Robot run")
  assert(vim.wo[panel].winbar:find("Stopped", 1, true), "Panel status: " .. vim.wo[panel].winbar)
  vim.cmd.wincmd "p"
end)

check("CI validation shortcut runs actionlint and reports workflow failures", function()
  local missing = optional(vim.fn.executable "actionlint" == 1, "actionlint")
  if missing then return missing end
  open ".github/workflows/test.yml"
  task_finished(action "<leader>mv")
  open ".github/workflows/invalid.yml"
  local failure = task_finished(action "<leader>mv", "FAILURE")
  assert(failure:find("runs-on", 1, true) or failure:find("unsupported", 1, true), failure)
end)

check("Python DAP launch, breakpoint, active frame and continue", function()
  local env = require "languages.env"
  local python = env.python(root)
  local installed = env.executable(root, "debugpy-adapter")
    or (python and vim.system({ python, "-c", "import debugpy" }):wait().code == 0)
  local missing = optional(installed, "debugpy adapter")
  if missing then return missing end
  open "scripts/debug_value.py"
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  local dap = require "dap"
  debug_stop(dap, function() action "<leader>dc" end, "debug_value.py", 3)
end)

check("Native DAP launch, breakpoint, active frame and continue", function()
  local program = vim.fs.joinpath(root, "build-qa", "check_math")
  assert(vim.uv.fs_stat(program), "Configure and build the fixture with debug symbols first")
  local env = require "languages.env"
  local installed = env.executable(root, "codelldb") or env.executable(root, "lldb-dap")
  if not installed and vim.fn.has "mac" == 1 and vim.fn.executable "xcrun" == 1 then
    installed = vim.system({ "xcrun", "--find", "lldb-dap" }):wait().code == 0
  end
  local missing = optional(installed, "CodeLLDB or lldb-dap")
  if missing then return missing end
  open "src/main.cpp"
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  local dap = require "dap"
  local config = vim.tbl_extend("force", dap.configurations.cpp[1], { program = program })
  debug_stop(dap, function() dap.run(config) end, "main.cpp", 3)
end)

check("RobotCode DAP launch, keyword breakpoint and continue", function()
  local env = require "languages.env"
  local robotcode = env.executable(root, "robotcode")
  local has_debugger = robotcode and vim.system({ robotcode, "debug-launch", "--help" }):wait().code == 0
  local missing = optional(has_debugger, "robotcode[debugger]")
  if missing then return missing end
  open "robot/pass.robot"
  vim.api.nvim_win_set_cursor(0, { 7, 0 })
  local dap = require "dap"
  local config =
    vim.tbl_extend("force", dap.configurations.robot[1], { outputDir = vim.fs.joinpath(root, "build-robot-dap") })
  debug_stop(dap, function() dap.run(config) end, "pass.robot", 7)
end)

local function open_tree(path, line)
  open(path)
  vim.api.nvim_win_set_cursor(0, { line, 0 })
  action "<leader>ts"
  local manager = require "neo-tree.sources.manager"
  local state = manager.get_state "tests"
  assert(vim.wait(wait_ms, function() return state.tests_loaded end, 30), "Test tree did not load")
  vim.wait(200)
  return state
end

local function select_node(state, name)
  vim.api.nvim_set_current_win(state.winid)
  for row, text in ipairs(vim.api.nvim_buf_get_lines(state.bufnr, 0, -1, false)) do
    if text:find(name, 1, true) then
      vim.api.nvim_win_set_cursor(state.winid, { row, 0 })
      return state.tree:get_node().extra.test
    end
  end
  error(
    name .. " is not in the test tree:\n" .. table.concat(vim.api.nvim_buf_get_lines(state.bufnr, 0, -1, false), "\n")
  )
end

local function close_tree()
  vim.cmd "Neotree close"
  require("neo-tree.sources.manager").get_state("tests").tests_loaded = nil
end

local function status_is(node, expected)
  local tests = require "ide.tests"
  vim.wait(wait_ms, function() return tests.status(node) == expected end, 30)
  assert(
    tests.status(node) == expected,
    node.name .. " is " .. tostring(tests.status(node)) .. ", expected " .. expected
  )
end

check("Test tree lists every framework, follows the cursor and jumps to a test", function()
  local missing = optional(require("languages.env").executable(root, "robotcode"), "robotcode")
  if missing then return missing end
  local state = open_tree("pytests/test_sample.py", 7)
  assert(state.tree:get_node().name == "test_square", "Cursor test is not selected: " .. state.tree:get_node().name)
  for _, name in ipairs { "Robot Framework (2)", "Uses A Python Library", "Pytest (2)", "test_zero" } do
    select_node(state, name)
  end
  select_node(state, "Uses A Python Library")
  vim.api.nvim_feedkeys(vim.keycode "<CR>", "x", false)
  assert(vim.endswith(vim.api.nvim_buf_get_name(0), "robot/pass.robot"), vim.api.nvim_buf_get_name(0))
  assert(vim.api.nvim_win_get_cursor(0)[1] == 10, "Jumped to line " .. vim.api.nvim_win_get_cursor(0)[1])
  close_tree()
end)

check("Test tree runs pytest classes and Robot suites and shows each outcome", function()
  local missing = optional(require("languages.env").executable(root, "robotcode"), "robotcode")
  if missing then return missing end
  local state = open_tree("pytests/test_sample.py", 7)
  local class = select_node(state, "TestMath")
  vim.api.nvim_feedkeys("r", "x", false)
  status_is(class, "passed")
  close_tree()
  state = open_tree("suites/cases/outcomes.robot", 3)
  local needs_setup = select_node(state, "Needs [parent] Setup?")
  vim.api.nvim_feedkeys("r", "x", false)
  status_is(needs_setup, "passed")
  local suite = select_node(state, "Cases")
  vim.api.nvim_feedkeys("r", "x", false)
  status_is(suite, "failed")
  status_is(select_node(state, "Skips On Purpose"), "skipped")
  status_is(needs_setup, "passed")
  require("ide.test_panel").close()
  close_tree()
end)

check("Nearest Robot test runs and debugs with its parent suite's setup", function()
  local missing = optional(require("languages.env").executable(root, "robotcode"), "robotcode[debugger]")
  if missing then return missing end
  open "suites/cases/outcomes.robot"
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  local output = task_finished(require("ide.tasks").robot "nearest")
  assert(output:find("1 test, 1 passed", 1, true), output)
  require("ide.test_panel").close()
  local tests = require "ide.tests"
  local key = vim.fs.joinpath(root, "suites/cases/outcomes.robot") .. "::Needs [parent] Setup?"
  tests.results[key] = nil
  debug_stop(require "dap", function() action "<leader>td" end, "outcomes.robot", 3)
  vim.wait(wait_ms, function() return tests.results[key] end, 30)
  assert(tests.results[key] == "passed", "Debugged test is " .. tostring(tests.results[key]))
end)

check("Test tree debugs a Robot test inside its parent suite and records the result", function()
  local missing = optional(require("languages.env").executable(root, "robotcode"), "robotcode[debugger]")
  if missing then return missing end
  local state = open_tree("suites/cases/outcomes.robot", 3)
  local node = select_node(state, "Needs [parent] Setup?")
  vim.cmd.wincmd "p"
  debug_stop(require "dap", function()
    vim.api.nvim_set_current_win(state.winid)
    vim.api.nvim_feedkeys("d", "x", false)
  end, "outcomes.robot", 3)
  status_is(node, "passed")
  close_tree()
end)

check("Test tree debugs and runs a CTest executable", function()
  local missing = optional(vim.uv.fs_stat(vim.fs.joinpath(root, "build-qa", "check_math")), "built fixture")
  if missing then return missing end
  local project = require "core.project"
  project.set_build_directory(root, "build-qa")
  local state = open_tree("src/main.cpp", 3)
  local node = select_node(state, "arithmetic")
  vim.api.nvim_feedkeys("r", "x", false)
  status_is(node, "passed")
  require("ide.test_panel").close()
  close_tree()
  open "src/main.cpp"
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  debug_stop(require "dap", function() require("ide.tasks").debug_test_node(node) end, "main.cpp", 3)
  project.set_build_directory(root, nil)
end)

check("Nearest pytest test debugs from the shortcut", function()
  local env = require "languages.env"
  local python = env.python(root)
  local installed = python and vim.system({ python, "-c", "import pytest" }):wait().code == 0
  local missing = optional(installed and env.executable(root, "debugpy-adapter"), "pytest and debugpy")
  if missing then return missing end
  open "pytests/test_sample.py"
  vim.api.nvim_win_set_cursor(0, { 7, 8 })
  debug_stop(require "dap", function() action "<leader>td" end, "test_sample.py", 7)
end)

check("A failing python shim is skipped for one that starts", function()
  local env = require "languages.env"
  local bin = vim.fs.joinpath(root, "shims")
  vim.fn.mkdir(bin, "p")
  local shim = vim.fs.joinpath(bin, "python")
  vim.fn.writefile({ "#!/bin/sh", "echo 'pyenv: python: command not found' >&2", "exit 127" }, shim)
  vim.uv.fs_chmod(shim, 493)
  local path = vim.env.PATH
  vim.env.PATH = bin .. ":" .. path
  local found = env.python(vim.fs.joinpath(root, "config"))
  vim.env.PATH = path
  assert(found and found ~= shim and vim.system({ found, "-c", "" }):wait().code == 0, "Selected " .. tostring(found))
  -- A nested file still finds the environment above it when its own root has none.
  local buf = open "robot/library.py"
  assert(env.python(vim.fs.joinpath(root, "config"), buf) == env.venv_python(root) or not env.venv_python(root))
end)

check("Merge conflicts are found, navigated and resolved in place", function()
  local dir = vim.fs.joinpath(root, "conflict")
  vim.fn.mkdir(dir, "p")
  local function git(...)
    local result = vim
      .system({
        "git",
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=fixture@example.invalid",
        "-c",
        "commit.gpgsign=false",
        "-c",
        "core.hooksPath=/dev/null",
        ...,
      }, { cwd = dir, text = true })
      :wait()
    return result.code, result.stdout .. result.stderr
  end
  local function commit(text, message)
    vim.fn.writefile({ "top", text, "bottom" }, vim.fs.joinpath(dir, "file.txt"))
    git("add", "file.txt")
    assert(git("commit", "-qm", message) == 0)
  end
  git("init", "-q", "-b", "main")
  commit("base", "base")
  git("switch", "-qc", "topic")
  commit("theirs", "topic")
  git("switch", "-q", "main")
  commit("ours", "main")
  assert(git("merge", "topic") ~= 0, "Fixture merge did not conflict")
  local buf = open "conflict/file.txt"
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  local function press(lhs) vim.api.nvim_feedkeys(vim.keycode(lhs), "xm", false) end
  press "]x"
  assert(vim.api.nvim_get_current_line():match "^<<<<<<<", "]x stopped at " .. vim.api.nvim_get_current_line())
  press "<Space>gxt"
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(buf, 0, -1, false), { "top", "theirs", "bottom" }))
  vim.cmd.edit { bang = true }
  local tabs = #vim.api.nvim_list_tabpages()
  action "<leader>gm"
  assert(vim.wait(wait_ms, function() return #vim.api.nvim_list_tabpages() > tabs end, 30), "Merge view did not open")
  local view = require("diffview.lib").get_current_view()
  assert(
    vim.wait(wait_ms, function() return view.files and #view.files.conflicting == 1 end, 30),
    "No conflicted file listed"
  )
  assert(
    vim.wait(wait_ms, function() return #vim.api.nvim_tabpage_list_wins(0) >= 4 end, 30),
    "Merge layout has too few windows"
  )
  vim.cmd "DiffviewClose"
end)

io.stdout:write(("Workflow checks: %d passed, %d skipped, %d failed\n"):format(checks.pass, checks.skip, checks.fail))
vim.cmd(checks.fail == 0 and "qa!" or "cquit!")
