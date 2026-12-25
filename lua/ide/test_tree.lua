-- Neo-tree source that adds a Tests tab next to Files, Buffers and Git.
-- ide.tests supplies the nodes and their results; ide.tasks runs and debugs them.
local tests = require "ide.tests"
local common = require "neo-tree.sources.common.commands"
local components = require "neo-tree.sources.common.components"
local manager = require "neo-tree.sources.manager"
local renderer = require "neo-tree.ui.renderer"
local utils = require "neo-tree.utils"

local M = { name = "tests", display_name = "󰙨 Tests" }

-- Trees with more tests than this open with their files collapsed.
local expand_limit = 60

local status_icons = {
  passed = { "", "DiagnosticOk" },
  failed = { "", "DiagnosticError" },
  skipped = { "", "DiagnosticWarn" },
  running = { "󰑮", "DiagnosticInfo" },
}
local kind_icons = { framework = { "󰙨", "Directory" }, suite = { "󰉋", "Directory" }, test = { "", "Comment" } }

M.components = vim.tbl_extend("force", components, {
  name = function(_, node)
    local highlight = node.type == "message" and "NeoTreeMessage"
      or node.type == "framework" and "NeoTreeRootName"
      or "NeoTreeFileName"
    return { text = node.name, highlight = highlight }
  end,
  test_status = function(_, node)
    local model = node.extra and node.extra.test
    local status = model and tests.status(model)
    local icon = status_icons[status]
    if not icon then
      icon = kind_icons[node.type] or { "󰋼", "Comment" }
      if node.type == "suite" and vim.fn.isdirectory(node.path or "") == 0 then icon = { "󰈙", "Comment" } end
    end
    return { text = icon[1] .. " ", highlight = icon[2] }
  end,
})

local row = { { "indent", with_expanders = true }, { "test_status" }, { "name" } }

M.default_config = {
  renderers = { framework = row, suite = row, test = row, message = row },
  window = {
    mappings = {
      ["<cr>"] = "open",
      ["<2-LeftMouse>"] = "open",
      ["o"] = "open_source",
      ["s"] = "open_vsplit",
      ["S"] = "open_split",
      ["r"] = "run",
      ["d"] = "debug",
      ["v"] = "toggle_output",
      ["R"] = "refresh",
    },
  },
}
-- File operations from the shared mappings have no meaning for tests.
for _, key in ipairs { "a", "A", "c", "m", "x", "p", "y", "t", "w", "T", "u", "U", "<C-r>", "<Tab>", "<C-S-i>", "<C-;>" } do
  M.default_config.window.mappings[key] = "noop"
end

local function model_at_cursor(state)
  local node = state.tree and state.tree:get_node()
  return node and node.extra and node.extra.test, node
end

local function go_to(state, model, command)
  if not model.path or vim.fn.isdirectory(model.path) == 1 then return end
  utils.open_file(state, model.path, command or "e")
  if not model.line then return end
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(model.line, last), 0 })
  vim.cmd "normal! zvzz"
end

M.commands = {
  refresh = function() manager.refresh(M.name) end,
  -- Enter goes to a test and expands anything that contains tests.
  open = function(state)
    local model, node = model_at_cursor(state)
    if not model then return end
    if node:has_children() then return common.toggle_node(state) end
    go_to(state, model)
  end,
  open_source = function(state)
    local model = model_at_cursor(state)
    if model then go_to(state, model) end
  end,
  open_split = function(state)
    local model = model_at_cursor(state)
    if model then go_to(state, model, "split") end
  end,
  open_vsplit = function(state)
    local model = model_at_cursor(state)
    if model then go_to(state, model, "vsplit") end
  end,
  run = function(state)
    local model = model_at_cursor(state)
    if model then require("ide.tasks").run_test_node(model) end
  end,
  -- The source window receives the debugger's stops, so show the test there first.
  debug = function(state)
    local model = model_at_cursor(state)
    if not model or not model.select then return end
    go_to(state, model)
    if vim.api.nvim_get_current_win() == state.winid then vim.cmd.wincmd "p" end
    require("ide.tasks").debug_test_node(model)
  end,
  toggle_output = function() require("ide.test_panel").toggle() end,
}
for _, pattern in ipairs {
  "node",
  "^close_window$",
  "source$",
  "preview",
  "^cancel$",
  "help",
  "auto_expand_width$",
  "quick_jump",
} do
  common._add_common_commands(M.commands, pattern)
end

local function items(models, expanded)
  return vim.tbl_map(function(model)
    if model.children and #model.children > 0 then table.insert(expanded, model.id) end
    return {
      id = model.id,
      name = model.name,
      type = model.kind,
      path = model.path,
      extra = { test = model, position = { (model.line or 1) - 1, 0 } },
      children = model.children and items(model.children, expanded),
    }
  end, models)
end

-- The test that contains the cursor of the source window.
local function test_at(models, buf, line)
  local path = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buf))
  local best
  for _, model in ipairs(path and models or {}) do
    tests.each_test(model, function(test)
      if test.path and test.line and test.line <= line and vim.uv.fs_realpath(test.path) == path then
        if not best or test.line > best.line then best = test end
      end
    end)
  end
  return best
end

local function show(state, models, buf, line)
  local first = not state.tests_loaded
  local expanded, total = {}, 0
  local nodes = items(models, expanded)
  for _, model in ipairs(models) do
    tests.each_test(model, function() total = total + 1 end)
  end
  if #nodes == 0 then
    nodes = { { id = "none", name = "No Robot, pytest or CTest tests found", type = "message", extra = {} } }
  end
  if total > expand_limit then expanded = vim.tbl_map(function(model) return model.id end, models) end
  -- Later refreshes keep whatever is expanded in the tree.
  state.default_expanded_nodes = first and expanded or {}
  state.tests_loaded = total > 0
  renderer.show_nodes(nodes, state, nil, function()
    local target = first and test_at(models, buf, line)
    if target then renderer.focus_node(state, target.id, true) end
  end)
end

function M.navigate(state, _, _, callback)
  local win = utils.get_appropriate_window(state)
  local buf = vim.api.nvim_win_get_buf(win)
  local line = vim.api.nvim_win_get_cursor(win)[1]
  state.path = require("core.project").root(buf)
  state.dirty = false
  if not state.tests_loaded then
    renderer.show_nodes({ { id = "loading", name = "Finding tests…", type = "message", extra = {} } }, state)
  end
  -- Only the newest request may draw; an older one can finish later.
  state.tests_request = (state.tests_request or 0) + 1
  local request = state.tests_request
  tests.discover(buf, function(models)
    if request ~= state.tests_request or not renderer.window_exists(state) then return end
    show(state, models, buf, line)
    if type(callback) == "function" then vim.schedule(callback) end
  end)
end

function M.setup()
  tests.on_change(function() manager.redraw(M.name) end)
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = vim.api.nvim_create_augroup("IdeTestTree", { clear = true }),
    pattern = { "*.robot", "*test*.py", "CMakeLists.txt" },
    callback = function() manager.refresh(M.name) end,
  })
end

return M
