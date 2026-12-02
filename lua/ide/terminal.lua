local M = {}
local shells = {}
local labels = { float = "Floating", horizontal = "Horizontal", vertical = "Vertical" }

local function size(direction)
  if direction == "horizontal" then return math.max(6, math.floor(vim.o.lines * 0.3)) end
  if direction == "vertical" then return math.max(20, math.floor(vim.o.columns * 0.35)) end
end

local function alive(terminal) return terminal.job_id and vim.fn.jobwait({ terminal.job_id }, 0)[1] == -1 end

function M.toggle(direction, new)
  local root = require("core.project").root()
  local key = root .. "\n" .. direction
  local list = shells[key] or {}
  shells[key] = list
  while list[#list] and not list[#list]:is_open() and not alive(list[#list]) do
    table.remove(list)
  end
  local terminal = not new and list[#list] or nil
  if not terminal then
    terminal = require("toggleterm.terminal").Terminal:new {
      dir = root,
      direction = direction,
      hidden = true,
      on_create = function(term) vim.b[term.bufnr].ide_project_root = root end,
      display_name = ("%s %s"):format(labels[direction], vim.fs.basename(root)),
    }
    table.insert(list, terminal)
  end
  terminal:toggle(size(direction))
  return terminal
end

local function select_shell()
  local choices = {}
  for _, list in pairs(shells) do
    for _, terminal in ipairs(list) do
      if alive(terminal) then table.insert(choices, terminal) end
    end
  end
  table.sort(choices, function(a, b) return a.id < b.id end)
  if #choices == 0 then return vim.notify "No active terminal sessions" end
  vim.ui.select(choices, {
    prompt = "Terminal session",
    format_item = function(term)
      return ("%d  %s  %s"):format(term.id, labels[term.direction], vim.fn.fnamemodify(term.dir, ":~"))
    end,
  }, function(term)
    if not term then return end
    if term:is_open() then
      vim.api.nvim_set_current_win(term.window)
    else
      term:open(size(term.direction))
    end
  end)
end

function M.setup_keys()
  local map = require("core.keys").map
  map("n", "<leader>vf", function() M.toggle "float" end, "Toggle floating project terminal")
  map("n", "<leader>vh", function() M.toggle "horizontal" end, "Toggle horizontal project terminal")
  map("n", "<leader>vv", function() M.toggle "vertical" end, "Toggle vertical project terminal")
  map("n", "<leader>vn", function()
    vim.ui.select({ "float", "horizontal", "vertical" }, { prompt = "New project terminal" }, function(direction)
      if direction then M.toggle(direction, true) end
    end)
  end, "Open another project terminal")
  map("n", "<leader>vs", select_shell, "Select a terminal session")
  map("t", "<Esc><Esc>", [[<C-\><C-n>]], "Leave terminal input mode")
end

return M
