-- Discovers Robot, pytest and CTest tests, remembers their latest results and
-- describes how to run or debug any part of them. The test tree draws this model;
-- ide.tasks runs a selection and languages.debug debugs one.
--
-- Node:      { id, name, kind = "framework"|"suite"|"test"|"message", path, line, key, select, children }
-- Selection: { framework, root, label, ... }, with the fields each runner below needs.
local M = { results = {} }
local env = require "languages.env"
local project = require "core.project"
local listeners = {}

function M.on_change(listener) table.insert(listeners, listener) end

local function changed()
  for _, listener in ipairs(listeners) do
    listener()
  end
end

local function real(path) return vim.uv.fs_realpath(path) or vim.fs.normalize(path) end

local function read(path)
  local file = path and io.open(path, "r")
  if not file then return end
  local content = file:read "*a"
  file:close()
  return content
end

local function read_json(path)
  local ok, value = pcall(vim.json.decode, read(path) or "", { luanil = { object = true, array = true } })
  if ok and type(value) == "table" then return value end
end

local function section(root, name)
  local value = project.settings(root)[name]
  return type(value) == "table" and value or {}
end

local function strings(value)
  return type(value) == "table" and vim.iter(value):filter(function(item) return type(item) == "string" end):totable()
    or {}
end

local function message(id, text) return { id = id, name = text, kind = "message" } end

-- Results -----------------------------------------------------------------------

local rank = { failed = 4, running = 3, passed = 2, skipped = 1 }

-- A suite shows its most significant child: a failure first, then a run in progress.
function M.status(node)
  if node.key then return M.results[node.key] end
  local status
  for _, child in ipairs(node.children or {}) do
    local value = M.status(child)
    if value and (not status or rank[value] > rank[status]) then status = value end
  end
  return status
end

function M.each_test(node, visit)
  if node.key then visit(node) end
  for _, child in ipairs(node.children or {}) do
    M.each_test(child, visit)
  end
end

local function unescape(text)
  text = text:gsub("&#(%d+);", function(code) return vim.fn.nr2char(tonumber(code)) end)
  return (text:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end

local function robot_key(source, name) return real(source) .. "::" .. name end

-- Robot writes one element per line. The last status inside a test is the test's own;
-- the ones before it belong to its keywords.
local function read_robot(path)
  local file = path and io.open(path, "r")
  if not file then return end
  local words = { PASS = "passed", FAIL = "failed", SKIP = "skipped" }
  local sources, test, status = {}, nil, nil
  for line in file:lines() do
    local tag = line:match "^%s*(</?%a+)"
    if tag == "<suite" then
      table.insert(sources, unescape(line:match ' source="(.-)"' or ""))
    elseif tag == "</suite" then
      table.remove(sources)
    elseif tag == "<test" then
      test, status = unescape(line:match ' name="(.-)"' or ""), nil
    elseif test and tag == "<status" then
      status = line:match ' status="(.-)"'
    end
    if test and line:find("</test>", 1, true) then
      M.results[robot_key(sources[#sources] or "", test)] = words[status]
      test = nil
    end
  end
  file:close()
end

local function read_ctest(path, dir)
  for attributes in (read(path) or ""):gmatch "<testcase%s+(.-)>" do
    local name, status = attributes:match 'name="(.-)"', attributes:match 'status="(.-)"'
    if name then
      M.results["ctest:" .. dir .. ":" .. unescape(name)] = ({ run = "passed", fail = "failed" })[status] or "skipped"
    end
  end
end

local function read_pytest(path)
  for id, outcome in pairs(read_json(path) or {}) do
    M.results[id] = outcome
  end
end

-- Loads the results a finished run left behind.
function M.record(selection, path)
  if selection.framework == "robot" then
    read_robot(path)
  elseif selection.framework == "pytest" then
    read_pytest(path)
  else
    read_ctest(path, selection.dir)
  end
  changed()
end

-- Shows the tests of a node as running. The returned function clears those that
-- never reported a result, for example after the run was stopped.
function M.mark_running(node)
  local keys = {}
  M.each_test(node, function(test)
    keys[test.key] = M.results[test.key] or false
    M.results[test.key] = "running"
  end)
  changed()
  return function()
    for key in pairs(keys) do
      if M.results[key] == "running" then M.results[key] = nil end
    end
    changed()
  end
end

-- Commands shared by running and debugging ------------------------------------------

-- Robot treats --test and --suite values as glob patterns.
function M.robot_pattern(name) return (name:gsub("[%[%*%?]", "[%0]")) end

-- Options from .nvim-ide.json: those for the robotcode command, then Robot's own.
function M.robot_options(root)
  local settings = section(root, "robot")
  local own = {}
  if type(settings.config) == "string" then vim.list_extend(own, { "-c", settings.config }) end
  if type(settings.profile) == "string" then vim.list_extend(own, { "-p", settings.profile }) end
  return own, strings(settings.args), settings
end

function M.pytest_command(selection, results)
  local plugin = vim.fs.joinpath(vim.fn.stdpath "config", "scripts")
  local args = { "-p", "editor_pytest" }
  vim.list_extend(args, strings(section(selection.root, "pytest").args))
  vim.list_extend(args, selection.ids)
  local path = vim.env.PYTHONPATH
  return args,
    {
      PYTHONPATH = path and path ~= "" and plugin .. ":" .. path or plugin,
      NVIM_PYTEST_RESULTS = results,
    }
end

-- CTest patterns are CMake regular expressions, where a class quotes most characters.
function M.ctest_pattern(names)
  local quoted = vim.tbl_map(
    function(name) return (name:gsub("[%.%*%+%?%(%)%|%$%[]", "[%0]"):gsub("[%^\\]", "\\%0")) end,
    names
  )
  return "^(" .. table.concat(quoted, "|") .. ")$"
end

-- Discovery -------------------------------------------------------------------------

local function count(node)
  local total = 0
  M.each_test(node, function() total = total + 1 end)
  return total
end

local function framework(id, title, children, select)
  local node = { id = id, kind = "framework", children = children, select = select }
  local total = count(node)
  node.name = total > 0 and ("%s (%d)"):format(title, total) or title
  return node
end

local function system(cmd, opts, done)
  local ok, err = pcall(vim.system, cmd, opts, vim.schedule_wrap(done))
  if not ok then vim.schedule(function() done { code = 1, stdout = "", stderr = tostring(err) } end) end
end

local function last_line(result)
  local text = vim.trim((result.stderr or "") ~= "" and result.stderr or result.stdout or "")
  return text:match "([^\n]+)$" or "unknown error"
end

-- Skips starting a test tool in projects that have no files for it.
local function with_files(root, globs, found, none)
  if vim.fn.executable "rg" == 0 then return found() end
  local cmd = { "rg", "--files" }
  for _, glob in ipairs(globs) do
    vim.list_extend(cmd, { "-g", glob })
  end
  system(cmd, { cwd = root, text = true }, function(result)
    if vim.trim(result.stdout or "") ~= "" then return found() end
    none()
  end)
end

local function has_init(dir)
  return vim.fn.isdirectory(dir) == 1 and vim.fn.glob(vim.fs.joinpath(dir, "__init__.{robot,rst,rest,txt,tsv}")) ~= ""
end

-- `top` is the outermost suite whose __init__ file applies here. Runs start from it,
-- narrowed by long name, so its Suite Setup and Teardown are never skipped.
local function robot_node(item, root, top)
  local function selection(targets, args)
    return { framework = "robot", root = root, label = item.name, targets = targets, args = args or {} }
  end
  if item.type == "test" or item.type == "task" then
    local name = M.robot_pattern(table.concat(vim.list_extend(vim.deepcopy(top.names), { item.name }), "."))
    return {
      id = "robot:" .. item.id,
      name = item.name,
      kind = "test",
      path = item.source,
      line = item.lineno,
      key = robot_key(item.source, item.name),
      select = selection({ top.target }, { "--test", name }),
    }
  end
  local node = { id = "robot:" .. item.id, name = item.name, kind = "suite", path = item.source }
  if top then
    top = { target = top.target, names = vim.list_extend(vim.deepcopy(top.names), { item.name }) }
    node.select = selection({ top.target }, { "--suite", M.robot_pattern(table.concat(top.names, ".")) })
  else
    if vim.fn.isdirectory(item.source) == 0 or has_init(item.source) then
      top = { target = item.source, names = { item.name } }
    end
    node.select = selection { item.source }
  end
  node.children = vim.tbl_map(function(child) return robot_node(child, root, top) end, item.children or {})
  return node
end

local function discover_robot(buf, done)
  local root = env.test_root(buf, env.robot_markers)
  local id, title = "robot", "Robot Framework"
  with_files(root, { "*.robot" }, function()
    local server, server_env = require("languages.robot").server(root)
    if not server then
      return done(framework(id, title, { message("robot:missing", "Install RobotCode with :MasonInstall robotcode") }))
    end
    local own, args, settings = M.robot_options(root)
    local cmd = vim.list_extend({ server, "-f", "json" }, own)
    vim.list_extend(cmd, { "discover", "all" })
    vim.list_extend(cmd, args)
    if type(settings.suite) == "string" then table.insert(cmd, settings.suite) end
    local function finish(result)
      -- Without `paths` in robot.toml there is no default suite; use the project itself.
      if
        result.code ~= 0
        and not vim.list_contains(cmd, ".")
        and last_line(result):find("Expected at least 1", 1, true)
      then
        table.insert(cmd, ".")
        return system(cmd, { cwd = root, env = server_env, text = true }, finish)
      end
      local ok, value = pcall(vim.json.decode, result.stdout or "", { luanil = { object = true, array = true } })
      if not ok or type(value) ~= "table" or not value.items then
        return done(framework(id, title, { message("robot:error", last_line(result)) }))
      end
      local suites = {}
      for _, workspace in ipairs(value.items) do
        for _, item in ipairs(workspace.children or {}) do
          table.insert(suites, robot_node(item, root))
        end
      end
      if #suites == 0 then return done(nil) end
      local targets = vim.tbl_map(function(node) return node.path end, suites)
      done(
        framework(
          id,
          title,
          suites,
          { framework = "robot", root = root, label = "all tests", targets = targets, args = {} }
        )
      )
    end
    system(cmd, { cwd = root, env = server_env, text = true }, finish)
  end, function() done(nil) end)
end

-- Turns `/root/tests/test_a.py::TestB::test_c[1]` ids into directories, files and classes.
local function pytest_tree(root, collected)
  local top = { children = {} }
  local suites = {}
  local function selection(label, id) return { framework = "pytest", root = root, label = label, ids = { id } } end
  local function suite(parent, id, name, path)
    if not suites[id] then
      suites[id] =
        { id = "pytest:" .. id, name = name, kind = "suite", path = path, children = {}, select = selection(name, id) }
      table.insert(parent.children, suites[id])
    end
    return suites[id]
  end
  local base = real(root)
  for _, test in ipairs(collected.tests) do
    -- A parameter may contain "::", so split names only before the first bracket.
    local path, names = test.id:match "^(.-)::(.*)$"
    local plain, parameters = (names or ""):match "^([^%[]*)(.*)$"
    local parts = vim.split(plain, "::", { plain = true })
    parts[#parts] = parts[#parts] .. parameters
    local parent, walked = top, base
    local relative = path and vim.fs.relpath(base, path)
    if relative then
      for _, name in ipairs(vim.split(relative, "/", { plain = true })) do
        walked = vim.fs.joinpath(walked, name)
        parent = suite(parent, walked, name, walked)
      end
    else
      walked = path or test.id
      parent = suite(parent, walked, vim.fs.basename(walked), walked)
    end
    for index = 1, #parts - 1 do
      walked = walked .. "::" .. parts[index]
      parent = suite(parent, walked, parts[index], path)
      parent.line = parent.line or test.line
    end
    table.insert(parent.children, {
      id = "pytest:" .. test.id,
      name = parts[#parts],
      kind = "test",
      path = path,
      line = test.line,
      key = test.id,
      select = selection(parts[#parts], test.id),
    })
  end
  for index, err in ipairs(collected.errors) do
    local path = err.id:match "^(.-)::" or err.id
    local node = message("pytest:error:" .. index, vim.fs.basename(path) .. ": " .. err.message)
    node.path = path
    table.insert(top.children, node)
  end
  return top.children
end

local function discover_pytest(buf, done)
  local root = env.test_root(buf, env.python_markers)
  local id, title = "pytest", "Pytest"
  with_files(root, { "*test*.py" }, function()
    local python = env.python(root, buf)
    if not python then return done(nil) end
    local output = vim.fn.tempname()
    local args, variables = M.pytest_command { root = root, ids = {} }
    variables.NVIM_PYTEST_COLLECT = output
    local cmd = vim.list_extend({ python, "-m", "pytest", "--collect-only", "-q" }, args)
    system(cmd, { cwd = root, env = variables, text = true }, function(result)
      local collected = read_json(output)
      vim.uv.fs_unlink(output)
      if not collected then
        -- A Python project without pytest has nothing to show.
        if (result.stderr or ""):find("No module named pytest", 1, true) then return done(nil) end
        return done(framework(id, title, { message("pytest:error", last_line(result)) }))
      end
      local children = pytest_tree(root, collected)
      if #children == 0 then return done(nil) end
      done(framework(id, title, children, { framework = "pytest", root = root, label = "all tests", ids = {} }))
    end)
  end, function() done(nil) end)
end

local function ctest_location(info, test)
  for _, property in ipairs(test.properties or {}) do
    -- gtest_discover_tests records where each test is defined.
    if property.name == "DEF_SOURCE_LINE" then
      local path, line = tostring(property.value):match "^(.*):(%d+)$"
      if path then return path, tonumber(line) end
    end
  end
  local graph = info.backtraceGraph or {}
  local entry = test.backtrace and (graph.nodes or {})[test.backtrace + 1]
  if entry then return (graph.files or {})[entry.file + 1], entry.line end
end

local function discover_ctest(buf, done)
  local root = project.root(buf)
  local id, title = "ctest", "CTest"
  if not vim.uv.fs_stat(vim.fs.joinpath(root, "CMakeLists.txt")) then return done(nil) end
  local dir = project.build_directory(root)
  if not vim.uv.fs_stat(vim.fs.joinpath(dir, "CTestTestfile.cmake")) then
    return done(framework(id, title, { message("ctest:missing", "Configure and build with Space mb to list tests") }))
  end
  system({ "ctest", "--test-dir", dir, "--show-only=json-v1" }, { cwd = root, text = true }, function(result)
    local ok, info = pcall(vim.json.decode, result.stdout or "", { luanil = { object = true, array = true } })
    if not ok or type(info) ~= "table" then
      return done(framework(id, title, { message("ctest:error", last_line(result)) }))
    end
    local children = {}
    for index, test in ipairs(info.tests or {}) do
      local path, line = ctest_location(info, test)
      local properties = {}
      for _, property in ipairs(test.properties or {}) do
        properties[property.name] = property.value
      end
      table.insert(children, {
        id = "ctest:" .. index .. ":" .. test.name,
        name = test.name,
        kind = "test",
        path = path,
        line = line,
        key = "ctest:" .. dir .. ":" .. test.name,
        select = {
          framework = "ctest",
          root = root,
          dir = dir,
          label = test.name,
          names = { test.name },
          command = test.command,
          cwd = properties.WORKING_DIRECTORY,
          environment = properties.ENVIRONMENT,
        },
      })
    end
    if #children == 0 then return done(nil) end
    done(
      framework(id, title, children, { framework = "ctest", root = root, dir = dir, label = "all tests", names = {} })
    )
  end)
end

-- Calls `done` once with the frameworks found for the project of `buf`.
function M.discover(buf, done)
  local sources = { discover_robot, discover_pytest, discover_ctest }
  local found, waiting = {}, #sources
  for index, discover in ipairs(sources) do
    discover(buf, function(node)
      found[index], waiting = node, waiting - 1
      if waiting > 0 then return end
      local frameworks = {}
      for position = 1, #sources do
        if found[position] then table.insert(frameworks, found[position]) end
      end
      vim.schedule(function() done(frameworks) end)
    end)
  end
end

return M
