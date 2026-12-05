-- Markdown preview in the browser through live-preview.nvim, which updates as you type.
local M = {}

local function plugin()
  require("lazy").load { plugins = { "live-preview.nvim" } }
  return require "livepreview", require "livepreview.config"
end

function M.preview(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local file = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
  if file == "" then return vim.notify("Save the Markdown buffer before previewing it", vim.log.levels.WARN) end
  local _, config = plugin()
  -- The server root is the working directory so relative images resolve. A file outside it
  -- is served from its own directory instead, because the server cannot reach it otherwise.
  local cwd = vim.fs.normalize(vim.uv.cwd() or "")
  config.set { dynamic_root = not vim.startswith(file, cwd .. "/") }
  vim.cmd.LivePreview { args = { "start", file } }
end

function M.stop()
  if not package.loaded.livepreview then return end
  local livepreview = plugin()
  if livepreview.is_running() then livepreview.close() end
end

function M.setup()
  local map = require("core.keys").map
  local ft = { ft = "markdown" }
  map("n", "<leader>op", function() M.preview(0) end, "Preview Markdown in browser", ft)
  map("n", "<leader>os", M.stop, "Stop Markdown preview", ft)
end

return M
