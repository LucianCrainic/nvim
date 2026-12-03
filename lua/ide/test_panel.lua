-- Bottom output panel for test runs, similar to the VS Code terminal panel.
-- One window is reused across runs; each run swaps its Overseer output buffer in.
local M = {}
local state = { win = nil, task = nil, keys = {}, interrupts = 0 }
local group = vim.api.nvim_create_augroup("IdeTestPanel", { clear = true })

local statuses = {
  PENDING = { "󰔟", "DiagnosticInfo", "Starting" },
  RUNNING = { "󰑮", "DiagnosticInfo", "Running" },
  SUCCESS = { "", "DiagnosticOk", "Passed" },
  FAILURE = { "", "DiagnosticError", "Failed" },
  CANCELED = { "", "DiagnosticWarn", "Stopped" },
  STOPPING = { "󰜺", "DiagnosticWarn", "Stopping" },
}

local function valid_win(win) return win ~= nil and vim.api.nvim_win_is_valid(win) end

local function task_buffer(task)
  local buf = task and not task:is_disposed() and task:get_bufnr()
  if buf and vim.api.nvim_buf_is_valid(buf) then return buf end
end

local function height() return math.max(8, math.floor(vim.o.lines * 0.3)) end

local function winbar(task)
  local status = task.status
  -- An interrupted run exits non-zero; show it as stopped rather than failed.
  if state.interrupts > 0 then status = task:is_running() and "STOPPING" or "CANCELED" end
  local icon, hl, label = unpack(statuses[status] or { "", "Comment", status })
  local duration = ""
  if task:is_complete() and task.time_start and task.time_end then
    duration = (" %ds"):format(task.time_end - task.time_start)
  end
  local hints = { task:is_running() and (state.interrupts > 0 and "C-c force" or "C-c stop") or "r rerun" }
  if not task:is_running() then
    for _, key in ipairs(state.keys) do
      if key.hint then table.insert(hints, key.hint) end
    end
  end
  table.insert(hints, "q close")
  hints = table.concat(hints, "  ")
  return ("%%#%s# %s %s%s %%*%%#Title#%s%%*%%=%%#Comment#%s %%*"):format(
    hl,
    icon,
    label,
    duration,
    task.name:gsub("%%", "%%%%"),
    hints
  )
end

local function refresh()
  if valid_win(state.win) and state.task then vim.wo[state.win].winbar = winbar(state.task) end
end

local function configure_window(win)
  local options = {
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    spell = false,
    wrap = true,
    winfixheight = true,
  }
  for name, value in pairs(options) do
    vim.api.nvim_set_option_value(name, value, { scope = "local", win = win })
  end
end

local function scroll_to_end(win)
  local buf = vim.api.nvim_win_get_buf(win)
  vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
end

-- Stop like a terminal does: the first two presses send Ctrl-C to the run, so
-- Robot stops gracefully and then forcefully while still writing its log.
-- A run that ignores both is killed on the third press.
local function interrupt()
  local task = state.task
  if not (task and task:is_running()) then return end
  local job = task.strategy and task.strategy.job_id
  state.interrupts = state.interrupts + 1
  if job and state.interrupts <= 2 then
    vim.api.nvim_chan_send(job, "\3")
  else
    task:stop()
  end
  refresh()
end

local function map_buffer(buf)
  local function map(lhs, rhs, desc) vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, desc = desc }) end
  map("q", M.close, "Close test output panel")
  map("<C-c>", interrupt, "Stop test run")
  map("s", interrupt, "Stop test run")
  map("r", function()
    if state.task and not state.task:is_running() then state.task:restart(true) end
  end, "Rerun tests")
  for _, key in ipairs(state.keys) do
    map(key[1], key[2], key[3])
  end
  -- The panel is an output view: keep it in Normal mode so the keys above work
  -- even after a click or `i`, instead of being typed into the test process.
  vim.api.nvim_clear_autocmds { group = group, buffer = buf }
  vim.api.nvim_create_autocmd("TermEnter", {
    group = group,
    buffer = buf,
    callback = function() vim.schedule(function() vim.cmd.stopinsert() end) end,
  })
end

local function attach(task)
  state.task = task
  state.interrupts = 0
  task:subscribe("on_status", function(current, status)
    -- A newer run took over the panel; drop this listener.
    if state.task ~= current then return true end
    if status == "RUNNING" then state.interrupts = 0 end
    -- Restarting a task creates a fresh output buffer; Overseer swaps it into
    -- the panel window, but buffer-local mappings have to be added again.
    local buf = task_buffer(current)
    if buf then map_buffer(buf) end
    refresh()
  end)
end

-- opts.keys: extra panel mappings as { lhs, rhs, desc, hint = "shown in the header" }.
function M.show(task, opts)
  opts = opts or {}
  -- Reopening the same run keeps its keys; a new run brings its own.
  if state.task ~= task then
    attach(task)
    state.keys = opts.keys or {}
  elseif opts.keys then
    state.keys = opts.keys
  end
  local buf = task_buffer(task)
  if not buf then return end
  map_buffer(buf)
  if valid_win(state.win) then
    vim.api.nvim_win_set_buf(state.win, buf)
  else
    -- win = -1 makes a full-width split along the bottom edge of the editor.
    state.win = vim.api.nvim_open_win(buf, false, { split = "below", win = -1, height = height() })
  end
  configure_window(state.win)
  scroll_to_end(state.win)
  refresh()
end

function M.close()
  if not valid_win(state.win) then return end
  if #vim.api.nvim_tabpage_list_wins(0) == 1 then vim.cmd.new() end
  vim.api.nvim_win_close(state.win, false)
  state.win = nil
end

function M.toggle()
  if valid_win(state.win) then return M.close() end
  if not task_buffer(state.task) then return vim.notify "No test output yet. Run a test first." end
  M.show(state.task)
end

return M
