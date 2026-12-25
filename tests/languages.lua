-- Run inside the configured, headless Neovim with a disposable fixture as cwd.
local checks = { pass = 0, skip = 0, fail = 0 }
local root = vim.uv.fs_realpath(vim.fn.getcwd())
local wait_ms = tonumber(vim.env.NVIM_TEST_TIMEOUT) or 8000
local strict = vim.env.NVIM_TEST_REQUIRE_TOOLS == "1"
local fixture_bin = vim.fs.joinpath(root, ".venv", "bin")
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

local function optional(...)
  for _, name in ipairs { ... } do
    if vim.fn.executable(name) == 1 or vim.fn.executable(vim.fs.joinpath(fixture_bin, name)) == 1 then return end
  end
  local names = table.concat({ ... }, " or ")
  assert(not strict, "Required tool is missing: " .. names)
  return "install " .. names
end

local function wait(label, condition)
  local value
  assert(
    vim.wait(wait_ms, function()
      value = condition()
      return value and true or false
    end, 30),
    "Timed out waiting for " .. label
  )
  return value
end

local function open(path, filetype)
  vim.cmd.edit { args = { vim.fs.joinpath(root, path) }, bang = true }
  local buf = vim.api.nvim_get_current_buf()
  assert(
    vim.bo[buf].filetype == filetype,
    path .. " resolved to filetype " .. vim.bo[buf].filetype .. ", expected " .. filetype
  )
  return buf
end

local function client_for(buf, name)
  return wait(
    name .. " to attach to " .. vim.api.nvim_buf_get_name(buf),
    function() return vim.lsp.get_clients({ bufnr = buf, name = name })[1] end
  )
end

local function request(client, method, params, buf)
  local response, transport_error = client:request_sync(method, params, wait_ms, buf)
  assert(response and not response.err, vim.inspect(transport_error or response))
  return response.result
end

local function diagnostics(buf, condition)
  return wait("diagnostics for " .. vim.api.nvim_buf_get_name(buf), function()
    for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
      if condition(diagnostic) then return diagnostic end
    end
  end)
end

local function position(row, token, client)
  local text = assert(vim.api.nvim_buf_get_lines(0, row - 1, row, true)[1])
  local column = assert(text:find(token, 1, true), token .. " is absent from fixture at line " .. row)
  vim.api.nvim_win_set_cursor(0, { row, column - 1 })
  return vim.lsp.util.make_position_params(0, client.offset_encoding)
end

local function target_contains(result, suffix)
  if type(result) ~= "table" then return false end
  local locations = vim.islist(result) and result or { result }
  for _, location in ipairs(locations) do
    local uri = location.uri or location.targetUri
    if uri and vim.endswith(vim.uri_to_fname(uri), suffix) then return true end
  end
  return false
end

local function includes_symbol(nodes, name)
  for _, symbol in ipairs(nodes or {}) do
    if symbol.name == name or includes_symbol(symbol.children, name) then return true end
  end
  return false
end

local files = {
  { "src/arithmetic.c", "c", "clangd", "clangd" },
  { "src/main.cpp", "cpp", "clangd", "clangd" },
  { "CMakeLists.txt", "cmake", "neocmake", "neocmakelsp" },
  { "make-example/Makefile", "make" },
  { "invalid.py", "python", "basedpyright", "basedpyright-langserver" },
  { "invalid.py", "python", "ruff", "ruff" },
  { "robot/pass.robot", "robot", "robotcode", "robotcode" },
  { "robot/demo.resource", "robot", "robotcode", "robotcode" },
  { "Dockerfile.custom", "dockerfile", "dockerls", "docker-langserver" },
  { "build.container.Dockerfile", "dockerfile", "dockerls", "docker-langserver" },
  { "compose.yaml", "yaml", "yamlls", "yaml-language-server" },
  { "docker-compose.yml", "yaml", "yamlls", "yaml-language-server" },
  { ".gitlab-ci.yml", "yaml", "yamlls", "yaml-language-server" },
  { ".gitlab/ci/template.yaml", "yaml", "yamlls", "yaml-language-server" },
  { ".github/workflows/test.yml", "yaml", "yamlls", "yaml-language-server" },
  { "config/generic.yaml", "yaml", "yamlls", "yaml-language-server" },
  { "scripts/hello.bash", "sh", "bashls", "bash-language-server" },
  { "scripts/posix", "sh", "bashls", "bash-language-server" },
  { "config/config.lua", "lua", "lua_ls", "lua-language-server" },
  { "config/data.json", "json", "jsonls", "vscode-json-language-server" },
  { "config/data.toml", "toml", "taplo", "taplo" },
  { "README.md", "markdown", "marksman", "marksman" },
  { "paper/main.tex", "tex", "texlab", "texlab" },
}

for _, item in ipairs(files) do
  local path, ft, name, executable = unpack(item)
  local label = name and ("%s attaches to %s (%s)"):format(name, path, ft) or (path .. " filetype is " .. ft)
  check(label, function()
    local buf = open(path, ft)
    if name then
      local missing = optional(executable)
      if missing then return missing end
      assert(client_for(buf, name).root_dir, name .. " did not resolve a workspace")
    end
  end)
end

check("Tree-sitter parses C, C++, Python, YAML, Markdown, TOML and Lua", function()
  for _, item in ipairs { files[1], files[2], files[5], files[11], files[20], files[21], files[22] } do
    local buf = open(item[1], item[2])
    local ok, parser = pcall(vim.treesitter.get_parser, buf)
    if not ok or not parser then
      assert(not strict, "Missing parser for " .. item[2])
      return "install parsers before running the syntax check"
    end
    assert(parser:parse()[1])
    assert(vim.treesitter.query.get(parser:lang(), "highlights"), "Missing highlights query for " .. item[2])
  end
end)

check("gd follows a LaTeX \\input to the included file through texlab", function()
  if optional "texlab" then return optional "texlab" end
  local buf = open("paper/main.tex", "tex")
  client_for(buf, "texlab")
  vim.api.nvim_win_set_cursor(0, { 6, 10 })
  vim.api.nvim_feedkeys("gd", "x", false)
  wait(
    "gd to open chapters/intro.tex",
    function() return vim.endswith(vim.api.nvim_buf_get_name(0), "chapters/intro.tex") end
  )
end)

check("texlab follows a project-defined reference macro", function()
  if optional "texlab" then return optional "texlab" end
  local buf = open("paper/main.tex", "tex")
  local client = client_for(buf, "texlab")
  assert(
    vim.tbl_contains(client.settings.texlab.experimental.labelReferenceCommands, "secref"),
    vim.inspect(client.settings.texlab.experimental)
  )
  local result = request(client, "textDocument/definition", position(5, "sec:chapter", client), buf)
  assert(target_contains(result, "chapters/intro.tex"), vim.inspect(result))
end)

check("Saving an included LaTeX part builds its main document", function()
  if optional "tectonic" then return optional "tectonic" end
  local buf = open("paper/chapters/intro.tex", "tex")
  vim.api.nvim_buf_set_lines(buf, 1, 1, false, { "\\undefinedmacro" })
  vim.cmd "silent write"
  local diagnostic = wait("a Tectonic error in the included part", function()
    return vim.iter(vim.diagnostic.get(buf)):find(function(d) return d.source == "tectonic" end)
  end)
  assert(diagnostic.lnum == 1, vim.inspect(diagnostic))
  vim.api.nvim_buf_set_lines(buf, 1, 2, false, {})
  vim.cmd "silent write"
  wait("the included part to build cleanly", function()
    return not vim.iter(vim.diagnostic.get(buf)):any(function(d) return d.source == "tectonic" end)
  end)
end)

check("Tectonic builds on save, reports errors and serves the PDF preview", function()
  if optional "tectonic" then return optional "tectonic" end
  local latex = require "languages.latex"
  local opened
  local ui_open = vim.ui.open
  vim.ui.open = function(url) opened = url end
  local buf = open("paper/main.tex", "tex")
  local function tectonic_errors()
    return vim.tbl_filter(function(d) return d.source == "tectonic" end, vim.diagnostic.get(buf))
  end
  vim.api.nvim_buf_set_lines(buf, 4, 4, false, { "\\undefinedmacro" })
  vim.cmd "silent write"
  local diagnostic = wait("a Tectonic error", function() return tectonic_errors()[1] end)
  assert(diagnostic.lnum == 4, vim.inspect(diagnostic))
  vim.api.nvim_buf_set_lines(buf, 4, 5, false, {})
  vim.cmd "silent write"
  wait(
    "a clean Tectonic build",
    function() return #tectonic_errors() == 0 and vim.uv.fs_stat(vim.fs.joinpath(root, "paper", "main.pdf")) end
  )
  latex.preview(buf)
  local url = wait("the preview URL", function() return opened end)
  vim.ui.open = ui_open
  local response = vim.system({ "curl", "-s", url .. "document.pdf" }):wait()
  latex.stop()
  assert(response.code == 0 and response.stdout:sub(1, 5) == "%PDF-", "The preview server did not return the PDF")
end)

check("clangd definitions, references and compilation diagnostics", function()
  if optional "clangd" then return optional "clangd" end
  local buf = open("src/main.cpp", "cpp")
  local client = client_for(buf, "clangd")
  local params = position(3, "answer", client)
  local result = request(client, "textDocument/definition", params, buf)
  assert(target_contains(result, "arithmetic.c") or target_contains(result, "arithmetic.h"), vim.inspect(result))
  params.context = { includeDeclaration = true }
  result = request(client, "textDocument/references", params, buf)
  assert(target_contains(result, "main.cpp"), vim.inspect(result))
  buf = open("src/invalid.c", "c")
  diagnostics(buf, function(diagnostic) return diagnostic.message:find("missing_symbol", 1, true) end)
end)

check("clangd resolves include and compile definition from separate CMake build directory", function()
  if optional "clangd" then return optional "clangd" end
  assert(vim.uv.fs_stat(vim.fs.joinpath(root, "build-debug", "compile_commands.json")), "Configure build-debug first")
  local buf = open("src/arithmetic.c", "c")
  local client = client_for(buf, "clangd")
  local result = request(client, "textDocument/definition", position(2, "BASE_VALUE", client), buf)
  -- The include must resolve to the fixture header. A command line macro need not define a file location.
  assert(result == nil or type(result) == "table", vim.inspect(result))
  result = request(client, "textDocument/definition", position(1, "arithmetic.h", client), buf)
  assert(target_contains(result, "include/arithmetic.h"), vim.inspect(result))
  for _, diagnostic in ipairs(vim.diagnostic.get(buf)) do
    assert(not diagnostic.message:match "BASE_VALUE", diagnostic.message)
  end
end)

check("filetype-local key switches between a C source and its header", function()
  if optional "clangd" then return optional "clangd" end
  local buf = open("src/arithmetic.c", "c")
  client_for(buf, "clangd")
  local map = vim.fn.maparg("<leader>lH", "n", false, true)
  assert(map.buffer == 1 and type(map.callback) == "function", vim.inspect(map.desc))
  map.callback()
  wait("source/header switch", function() return vim.endswith(vim.api.nvim_buf_get_name(0), "include/arithmetic.h") end)
end)

check("Basedpyright type checking and Ruff lint attach concurrently", function()
  local missing = optional "basedpyright-langserver" or optional "ruff"
  if missing then return missing end
  local buf = open("invalid.py", "python")
  local pyright = client_for(buf, "basedpyright")
  if vim.fn.executable(vim.fs.joinpath(fixture_bin, "python")) == 1 then
    assert(
      vim.deep_equal(
        vim.tbl_get(pyright.config.settings, "python", "pythonPath"),
        vim.fs.joinpath(fixture_bin, "python")
      ),
      "Basedpyright did not select the fixture virtual environment"
    )
  end
  local ruff = client_for(buf, "ruff")
  assert(not ruff:supports_method("textDocument/hover", buf), "Ruff duplicates Basedpyright hover")
  diagnostics(buf, function(value) return value.message:find("not assignable", 1, true) end)
  diagnostics(buf, function(value) return tostring(value.code) == "F401" end)
end)

check("Robot Tree-sitter parses Test Tags for folds and spell regions", function()
  local buf = open("robot/pass.robot", "robot")
  local ok, parser = pcall(vim.treesitter.get_parser, buf, "robot")
  if not ok or not parser then
    assert(not strict, "Robot Tree-sitter parser is missing")
    return "install the Robot parser"
  end
  assert(not parser:parse()[1]:root():has_error(), "Valid Robot syntax produced a Tree-sitter error")
  assert(vim.treesitter.query.get("robot", "context"), "Robot has no sticky context query")
end)

-- The robot_syntax group with the highest priority on the first character of `text` in `row`.
local function robot_group(buf, row, text)
  local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, true)[1]
  local col = assert(line:find(text, 1, true), text .. " is absent from line " .. row) - 1
  local best
  local ns = require("languages.robot_syntax").namespace
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, { row - 1, 0 }, { row - 1, -1 }, { details = true })) do
    local details = mark[4]
    if mark[3] <= col and col < details.end_col and (not best or details.priority > best.priority) then
      best = details
    end
  end
  return best and best.hl_group
end

-- Every painted span must equal a fresh tokenization of the whole buffer.
local function robot_paint_matches(buf)
  local grammar = require "languages.robot_grammar"
  local ns = require("languages.robot_syntax").namespace
  local painted, expected = {}, {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    table.insert(painted, ("%d:%d-%d %s"):format(mark[2], mark[3], mark[4].end_col, mark[4].hl_group))
  end
  local state = grammar.initial_state()
  for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local spans
    spans, state = grammar.tokenize(line, state)
    for _, span in ipairs(spans) do
      if span[2] > span[1] then
        table.insert(expected, ("%d:%d-%d %s.robot"):format(row - 1, span[1], span[2], span[3]))
      end
    end
  end
  table.sort(painted)
  table.sort(expected)
  return table.concat(painted, "\n") == table.concat(expected, "\n")
end

check("Robot colours follow RobotCode's grammar where Tree-sitter's stops", function()
  local buf = open("robot_syntax/colours.robot", "robot")
  wait("Robot syntax extmarks", function() return robot_group(buf, 1, "* Settings") end)
  for _, item in ipairs {
    { 1, "* Settings", "@markup.heading" },
    { 2, "bold", "@markup.strong" },
    { 3, "AS", "@keyword.import" },
    { 6, "HOME", "@variable" },
    { 6, "\\\\", "@string.escape" },
    { 10, "Loops", "@function" },
    { 11, "GROUP", "@keyword" },
    { 11, "Named", "@string" },
    { 12, "IN RANGE", "@operator" },
    { 13, "and", "@keyword" },
    { 13, "1", "@number" },
    { 14, "[", "@punctuation.special" },
    { 14, "# trailing", "@comment" },
    { 18, "Set Variable", "@function.call" },
    { 18, "len", "@function.builtin" },
    { 21, "Free text", "@comment" },
  } do
    local group = robot_group(buf, item[1], item[2])
    assert(group == item[3] .. ".robot", ("line %d %q is %s, expected %s"):format(item[1], item[2], group, item[3]))
  end
  -- Without its header, the test case is read as a variable in the section above.
  vim.api.nvim_buf_set_lines(buf, 8, 9, false, {})
  wait("Robot repaint after removing a header", function() return robot_group(buf, 9, "Loops") ~= "@function.robot" end)
  assert(robot_paint_matches(buf), "Incremental Robot painting differs from a full tokenization")
  vim.cmd.undo()
  wait("Robot repaint after undo", function() return robot_group(buf, 10, "Loops") == "@function.robot" end)
  assert(robot_paint_matches(buf), "Robot painting differs from a full tokenization after undo")
  vim.cmd.edit { bang = true }
end)

check("RobotCode semantic tokens use VSCode's Gruvbox Dark styles", function()
  local palette = require("gruvbox").palette
  local function hl(name) return vim.api.nvim_get_hl(0, { name = name }) end
  local header = hl "@lsp.type.headerSettings.robot"
  assert(
    header.fg == tonumber(palette.bright_red:sub(2), 16) and header.bold and header.underline and header.nocombine,
    vim.inspect(header)
  )
  assert(hl("@lsp.type.variable.robot").fg == tonumber(palette.light1:sub(2), 16))
  assert(hl("@lsp.mod.builtin.robot").italic and not hl("@lsp.mod.builtin.robot").nocombine)
  if optional "robotcode" then return optional "robotcode" end
  local buf = open("robot/pass.robot", "robot")
  client_for(buf, "robotcode")
  wait("RobotCode semantic header token", function()
    return vim
      .iter(vim.inspect_pos(buf, 0, 0).semantic_tokens)
      :any(function(token) return token.opts.hl_group == "@lsp.type.headerSettings.robot" end)
  end)
end)

check("RobotCode imports resource and Python keywords, exposes test symbols and reports invalid keywords", function()
  if optional "robotcode" then return optional "robotcode" end
  local buf = open("robot/pass.robot", "robot")
  local client = client_for(buf, "robotcode")
  local result = request(client, "textDocument/definition", position(7, "Fixture Value", client), buf)
  assert(target_contains(result, "demo.resource"), vim.inspect(result))
  result = request(client, "textDocument/definition", position(11, "Say Hello", client), buf)
  assert(target_contains(result, "library.py"), vim.inspect(result))
  result = request(client, "textDocument/documentSymbol", { textDocument = { uri = vim.uri_from_bufnr(buf) } }, buf)
  assert(includes_symbol(result, "Uses A Resource"), vim.inspect(result))
  local edited = "    ${number}=    Fixt"
  vim.api.nvim_buf_set_lines(buf, 6, 7, false, { edited })
  vim.api.nvim_win_set_cursor(0, { 7, #edited })
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  params.position.character = #edited
  result = request(client, "textDocument/completion", params, buf)
  assert(
    vim.tbl_contains(vim.tbl_map(function(value) return value.label end, result.items or result), "Fixture Value"),
    vim.inspect(result)
  )
  vim.cmd.edit { bang = true }
  client_for(buf, "robotcode")
  vim.api.nvim_win_set_cursor(0, { 7, 18 })
  local mapping = vim.fn.maparg("gd", "n", false, true)
  assert(mapping.buffer == 1 and mapping.callback, "Missing Robot definition mapping")
  mapping.callback()
  wait("Robot gd to open a resource definition", function() return vim.fn.expand "%:t" == "demo.resource" end)
  buf = open("robot_errors/invalid.robot", "robot")
  client_for(buf, "robotcode")
  diagnostics(buf, function(value) return value.message:find("This Keyword Does Not Exist", 1, true) end)
end)

check("YAML language server chooses separate CI/Compose schemas with no generic-file leakage", function()
  if optional "yaml-language-server" then return optional "yaml-language-server" end
  for _, item in ipairs {
    { ".github/workflows/test.yml", "github-workflow" },
    { ".gitlab-ci.yml", "gitlab-org" },
    { ".gitlab/ci/template.yaml", "gitlab-org" },
    { "compose.yaml", "compose-spec" },
    { "docker-compose.yml", "compose-spec" },
    { "config/generic.yaml" },
  } do
    local buf = open(item[1], "yaml")
    local client = client_for(buf, "yamlls")
    local result = request(client, "yaml/get/jsonSchema", vim.uri_from_bufnr(buf), buf)
    if item[2] then
      assert(
        type(result) == "table" and #result == 1 and result[1].uri:find(item[2], 1, true),
        item[1] .. ": " .. vim.inspect(result)
      )
    else
      assert(result == nil or #result == 0, item[1] .. ": " .. vim.inspect(result))
    end
  end
  local buf = open("config/invalid.yaml", "yaml")
  client_for(buf, "yamlls")
  diagnostics(buf, function(value) return value.severity == vim.diagnostic.severity.ERROR end)
end)

check("GitLab, GitHub and Compose schemas load and validate", function()
  if optional "yaml-language-server" then return optional "yaml-language-server" end
  -- A dead schema URL still counts as selected, so check for the mistake it should report.
  for _, item in ipairs {
    { ".gitlab/ci/invalid.yml", "Expected" },
    { ".github/workflows/invalid.yml", "unsupported" },
    { "docker-compose.yml", "bogus_key" },
  } do
    local buf = open(item[1], "yaml")
    client_for(buf, "yamlls")
    diagnostics(buf, function(value) return value.message:find(item[2], 1, true) end)
    for _, value in ipairs(vim.diagnostic.get(buf)) do
      assert(not value.message:find("Unable to load schema", 1, true), value.message)
    end
  end
end)

check("Docker language server reports a malformed Dockerfile", function()
  if optional "docker-langserver" then return optional "docker-langserver" end
  local buf = open("Dockerfile.invalid", "dockerfile")
  client_for(buf, "dockerls")
  diagnostics(buf, function(value) return value.message:lower():find("instruction", 1, true) end)
end)

check("ShellCheck publishes diagnostics through nvim-lint", function()
  if optional "shellcheck" then return optional "shellcheck" end
  local buf = open("scripts/invalid.sh", "sh")
  diagnostics(buf, function(value) return value.source == "shellcheck" end)
end)

check("actionlint flags malformed GitHub Actions only", function()
  if optional "actionlint" then return optional "actionlint" end
  local buf = open(".github/workflows/invalid.yml", "yaml")
  local function is_actionlint(value) return vim.startswith(value.source or "", "actionlint") end
  diagnostics(buf, is_actionlint)
  buf = open("config/generic.yaml", "yaml")
  assert(not vim.iter(vim.diagnostic.get(buf)):any(is_actionlint))
end)

check("Conform invokes clang-format through the configured filetype route", function()
  if optional "clang-format" then return optional "clang-format" end
  local buf = open("src/main.cpp", "cpp")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "int main(){return 0;}" })
  local ok, err = require("conform").format { bufnr = buf, async = false, lsp_format = "never" }
  assert(ok, tostring(err))
  assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] ~= "int main(){return 0;}")
  vim.cmd.edit { bang = true }
end)

io.stdout:write(("Language checks: %d passed, %d skipped, %d failed\n"):format(checks.pass, checks.skip, checks.fail))
vim.cmd(checks.fail == 0 and "qa!" or "cquit!")
