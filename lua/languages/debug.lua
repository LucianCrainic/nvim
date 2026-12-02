local M = {}
local function notify_missing(name)
  vim.notify(name .. " is unavailable. Install it with Mason or provide it on PATH.", vim.log.levels.WARN)
end

function M.configure()
  local dap = require "dap"
  local env = require "languages.env"
  local root = function() return require("core.project").root(0) end
  local ui = require "dapui"
  ui.setup()
  require("nvim-dap-virtual-text").setup()
  dap.listeners.after.event_initialized.ide = function() ui.open() end
  dap.listeners.before.event_terminated.ide = function() ui.close() end
  dap.listeners.before.event_exited.ide = function() ui.close() end
  dap.adapters.lldb = function(callback)
    local cmd = env.executable(root(), "codelldb") or env.executable(root(), "lldb-dap")
    if not cmd and vim.fn.has "mac" == 1 and vim.fn.executable "xcrun" == 1 then
      local result = vim.system({ "xcrun", "--find", "lldb-dap" }, { text = true }):wait()
      if result.code == 0 then cmd = vim.trim(result.stdout) end
    end
    if not cmd or cmd == "" then
      notify_missing "codelldb or lldb-dap"
      return
    end
    if cmd:match "codelldb$" then
      callback { type = "server", port = "${port}", executable = { command = cmd, args = { "--port", "${port}" } } }
    else
      callback { type = "executable", command = cmd }
    end
  end
  local native = {
    {
      name = "Launch executable",
      type = "lldb",
      request = "launch",
      program = function()
        return vim.fn.input("Executable: ", require("core.project").build_directory(root()) .. "/", "file")
      end,
      cwd = root,
      stopOnEntry = false,
    },
  }
  dap.configurations.c = native
  dap.configurations.cpp = native
  dap.adapters.python = function(callback)
    local adapter = env.executable(root(), "debugpy-adapter")
    if adapter then
      callback { type = "executable", command = adapter }
      return
    end
    local python = env.python(root())
    if not python then
      notify_missing "Python and debugpy"
      return
    end
    callback { type = "executable", command = python, args = { "-m", "debugpy.adapter" } }
  end
  dap.configurations.python = {
    {
      name = "Launch current file",
      type = "python",
      request = "launch",
      program = "${file}",
      cwd = root,
      pythonPath = function() return env.python(root()) or "python3" end,
    },
  }
  -- RobotCode asks the client to acknowledge its synchronous test events.
  for _, event in ipairs { "robotEnqueued", "robotStarted", "robotEnded", "robotLog", "robotMessage", "robotSetFailed" } do
    dap.listeners.after["event_" .. event].robotcode_sync = function(session, body)
      if body and body.synced then session:request("robot/sync", {}, function() end) end
    end
  end
  dap.adapters.robotcode = function(callback)
    local command = env.executable(root(), "robotcode")
    if not command then
      notify_missing "RobotCode debugger (install robotcode[debugger] in the project environment)"
      return
    end
    callback {
      type = "pipe",
      pipe = "${pipe}",
      executable = { command = command, args = { "debug-launch", "--pipe-server", "${pipe}" } },
    }
  end
  dap.configurations.robot = {
    {
      name = "Debug current Robot suite",
      type = "robotcode",
      request = "launch",
      target = "${file}",
      cwd = function() return root() end,
      console = "internalConsole",
      python = function() return env.python(root()) or "python3" end,
    },
  }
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
