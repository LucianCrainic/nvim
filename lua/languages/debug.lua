local M = {}
local env = require "languages.env"

local function robot_root() return env.test_root(0, env.robot_markers) end

local function notify_missing(name)
  vim.notify(name .. " is unavailable. Install it with Mason or provide it on PATH.", vim.log.levels.WARN)
end

function M.configure()
  local dap = require "dap"
  local root = function() return require("core.project").root(0) end
  local ui = require "dapui"
  ui.setup()
  require("nvim-dap-virtual-text").setup()
  dap.listeners.after.event_initialized.ide = function() ui.open() end
  dap.listeners.before.event_terminated.ide = function() ui.close() end
  dap.listeners.before.event_exited.ide = function() ui.close() end
  -- Launches from the test tree have no source buffer, so adapters follow the configuration's directory.
  local function config_root(config) return type(config.cwd) == "string" and config.cwd or root() end
  for name, sign in pairs {
    DapBreakpoint = { text = "●", texthl = "DiagnosticError" },
    DapBreakpointCondition = { text = "◆", texthl = "DiagnosticWarn" },
    DapBreakpointRejected = { text = "○", texthl = "DiagnosticHint" },
    DapLogPoint = { text = "◇", texthl = "DiagnosticInfo" },
    DapStopped = { text = "▶", texthl = "DiagnosticOk", linehl = "Visual" },
  } do
    vim.fn.sign_define(name, sign)
  end
  dap.adapters.lldb = function(callback, config)
    local project_root = config_root(config)
    local cmd = env.executable(project_root, "codelldb") or env.executable(project_root, "lldb-dap")
    if not cmd and vim.fn.has "mac" == 1 and vim.fn.executable "xcrun" == 1 then
      local result = vim.system({ "xcrun", "--find", "lldb-dap" }, { text = true }):wait()
      if result.code == 0 then cmd = vim.trim(result.stdout) end
    end
    if not cmd or cmd == "" then
      notify_missing "codelldb or lldb-dap"
      return
    end
    if cmd:match "codelldb$" then
      callback {
        type = "server",
        port = "${port}",
        executable = { command = cmd, args = { "--port", "${port}" } },
        -- CTest and lldb-dap describe variables as NAME=value strings, CodeLLDB as a table.
        enrich_config = function(launch, on_config)
          if vim.islist(launch.env or {}) then
            local variables = vim.empty_dict()
            for _, item in ipairs(launch.env or {}) do
              local name, value = item:match "^(.-)=(.*)$"
              if name then variables[name] = value end
            end
            launch = vim.tbl_extend("force", launch, { env = variables })
          end
          on_config(launch)
        end,
      }
    else
      callback { type = "executable", command = cmd, options = { initialize_timeout_sec = 15 } }
    end
  end
  local program
  local native = {
    {
      name = "Launch executable",
      type = "lldb",
      request = "launch",
      program = function()
        local default = program or (require("core.project").build_directory(root()) .. "/")
        local choice = vim.fn.input("Executable: ", default, "file")
        if choice == "" then return dap.ABORT end
        program = choice
        return choice
      end,
      cwd = root,
      stopOnEntry = false,
    },
  }
  dap.configurations.c = native
  dap.configurations.cpp = native
  dap.adapters.python = function(callback, config)
    local project_root = config_root(config)
    local options = { initialize_timeout_sec = 15 }
    local adapter = env.executable(project_root, "debugpy-adapter")
    if adapter then
      callback { type = "executable", command = adapter, options = options }
      return
    end
    local python = env.python(project_root, 0)
    if not python then
      notify_missing "Python and debugpy"
      return
    end
    callback { type = "executable", command = python, args = { "-m", "debugpy.adapter" }, options = options }
  end
  dap.configurations.python = {
    {
      name = "Launch current file",
      type = "python",
      request = "launch",
      program = "${file}",
      cwd = root,
      pythonPath = function() return env.python(root(), 0) or "python3" end,
    },
  }
  -- RobotCode asks the client to acknowledge its synchronous test events.
  for _, event in ipairs { "robotEnqueued", "robotStarted", "robotEnded", "robotLog", "robotMessage", "robotSetFailed" } do
    dap.listeners.after["event_" .. event].robotcode_sync = function(session, body)
      if body and body.synced then session:request("robot/sync", {}, function() end) end
    end
  end
  dap.adapters.robotcode = function(callback, config)
    local command = env.executable(config_root(config), "robotcode")
    if not command then
      notify_missing "RobotCode debugger (install robotcode[debugger] in the project environment)"
      return
    end
    callback {
      type = "pipe",
      pipe = "${pipe}",
      executable = { command = command, args = { "debug-launch", "--pipe-server", "${pipe}" } },
      options = { initialize_timeout_sec = 15 },
    }
  end
  dap.configurations.robot = {
    {
      name = "Debug current Robot suite",
      type = "robotcode",
      request = "launch",
      target = "${file}",
      cwd = function() return robot_root() end,
      console = "internalConsole",
      python = function() return (require("languages.robot").debug_python(robot_root(), 0)) or dap.ABORT end,
      env = function() return select(2, require("languages.robot").debug_python(robot_root(), 0)) or {} end,
    },
  }
end

local function robot_config(selection, output)
  local python, variables = require("languages.robot").debug_python(selection.root, 0)
  if not python then return notify_missing "RobotCode debugger" end
  local own, args, settings = require("ide.tests").robot_options(selection.root)
  if type(settings.argumentfile) == "string" then vim.list_extend(args, { "--argumentfile", settings.argumentfile }) end
  vim.list_extend(args, selection.args)
  return {
    type = "robotcode",
    robotCodeArgs = own,
    args = vim.list_extend(args, selection.targets),
    outputDir = output,
    console = "internalConsole",
    python = python,
    env = variables,
  },
    vim.fs.joinpath(output, "output.xml")
end

local function pytest_config(selection, output)
  local python = env.python(selection.root, 0)
  if not python then return notify_missing "Python" end
  local args, variables = require("ide.tests").pytest_command(selection, output)
  return { type = "python", module = "pytest", args = args, env = variables, pythonPath = python }, output
end

local function ctest_config(selection)
  local command = selection.command
  if not command or vim.fn.executable(command[1]) ~= 1 then
    return vim.notify("Build the project before debugging " .. selection.label, vim.log.levels.WARN)
  end
  return {
    type = "lldb",
    program = command[1],
    args = vim.list_slice(command, 2),
    cwd = selection.cwd or selection.root,
    env = selection.environment,
  }
end

-- Debugs a selection described by ide.tests and loads its results when the session ends.
function M.debug_tests(selection)
  local configs = { robot = robot_config, pytest = pytest_config, ctest = ctest_config }
  local config, results = configs[selection.framework](selection, vim.fn.tempname())
  if not config then return end
  local dap = require "dap"
  if not next(require("dap.breakpoints").get()) then
    vim.notify "No breakpoints set, so the test runs to its end. Space db adds one."
  end
  local id, name = "ide_tests", "Debug " .. selection.label
  if results then
    dap.listeners.on_session[id] = function(_, session)
      if not session or session.config.name ~= name then return end
      dap.listeners.on_session[id] = nil
      session.on_close[id] = function()
        vim.schedule(function() require("ide.tests").record(selection, results) end)
      end
    end
  end
  dap.run(vim.tbl_extend("keep", config, { name = name, request = "launch", cwd = selection.root }))
end

function M.setup_keys()
  local map = require("core.keys").map
  local function action(fn)
    return function()
      local dap = require "dap"
      fn(dap)
    end
  end
  map("n", "<leader>db", action(function(d) d.toggle_breakpoint() end), "Toggle breakpoint")
  map(
    "n",
    "<leader>dB",
    action(function(d) d.set_breakpoint(vim.fn.input "Breakpoint condition: ") end),
    "Conditional breakpoint"
  )
  map("n", "<leader>dc", action(function(d) d.continue() end), "Start or continue debugging")
  map("n", "<leader>di", action(function(d) d.step_into() end), "Step into")
  map("n", "<leader>do", action(function(d) d.step_over() end), "Step over")
  map("n", "<leader>dO", action(function(d) d.step_out() end), "Step out")
  map("n", "<leader>dp", action(function(d) d.pause() end), "Pause debugger")
  map("n", "<leader>dr", action(function(d) d.restart() end), "Restart debugger")
  map("n", "<leader>dt", action(function(d) d.terminate() end), "Terminate debugger")
  map("n", "<leader>du", action(function() require("dapui").toggle() end), "Toggle debugger panels")
  map("n", "<leader>de", action(function() require("dapui").eval() end), "Inspect expression")
  map("n", "<leader>dw", action(function() require("dapui").elements.watches.add() end), "Add watch")
  map("n", "<leader>dd", action(function(d) d.repl.toggle() end), "Toggle debug console")
end
return M
