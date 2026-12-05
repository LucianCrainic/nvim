local M = {}

local function feed(keys) vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "m", false) end

function M.setup()
  require("mini.surround").setup { silent = true }
  require("mini.ai").setup {
    mappings = {
      around_next = "aN",
      inside_next = "iN",
      around_last = "aL",
      inside_last = "iL",
    },
    n_lines = 100,
    silent = true,
  }
  require("mini.move").setup {
    mappings = {
      left = "",
      right = "",
      down = "",
      up = "",
      line_left = "",
      line_right = "",
      line_down = "",
      line_up = "",
    },
  }
end

function M.ibl()
  return {
    indent = { char = "│", tab_char = "│" },
    scope = { enabled = true, show_start = true, show_end = false, char = "┃" },
    exclude = {
      filetypes = { "help", "alpha", "dashboard", "neo-tree", "neo-tree-popup", "TelescopePrompt", "Trouble", "lazy" },
    },
    whitespace = { remove_blankline_trail = true },
  }
end

function M.setup_keys()
  local keys = require("core.keys").map
  keys("n", "<leader>ra", function()
    require "mini.surround"
    feed "sa"
  end, "Add surrounding")
  keys({ "n", "x" }, "<leader>rd", function()
    require "mini.surround"
    feed "sd"
  end, "Delete surrounding")
  keys({ "n", "x" }, "<leader>rr", function()
    require "mini.surround"
    feed "sr"
  end, "Replace surrounding")
  keys("n", "<leader>rc", function() feed "gcc" end, "Toggle comment on line")
  keys("x", "<leader>rc", function() feed "gc" end, "Toggle comment on selection")

  -- zc, zo and za fail with E490 where no fold exists, for example in buffers without Tree-sitter.
  local function fold(command)
    return function()
      if not pcall(vim.cmd.normal, { vim.v.count1 .. command, bang = true }) then
        vim.notify("No fold at the cursor", vim.log.levels.INFO)
      end
    end
  end
  keys("n", "<leader>za", fold "za", "Toggle fold")
  keys("n", "<leader>zA", fold "zA", "Toggle fold recursively")
  keys("n", "<leader>zc", fold "zc", "Close fold")
  keys("n", "<leader>zC", fold "zC", "Close fold recursively")
  keys("n", "<leader>zo", fold "zo", "Open fold")
  keys("n", "<leader>zO", fold "zO", "Open fold recursively")
  keys("n", "<leader>zm", fold "zM", "Fold all")
  keys("n", "<leader>zr", fold "zR", "Unfold all")
  keys("n", "<leader>zf", fold "zMzv", "Fold everything except the cursor")
  keys("n", "<leader>z1", function() vim.wo.foldlevel = 0 end, "Show top-level blocks only")
  keys("n", "<leader>z2", function() vim.wo.foldlevel = 1 end, "Show two fold levels")

  for _, direction in ipairs {
    { key = "<M-j>", way = "down", desc = "Move line or selection down" },
    { key = "<M-k>", way = "up", desc = "Move line or selection up" },
    { key = "<M-h>", way = "left", desc = "Move line or selection left" },
    { key = "<M-l>", way = "right", desc = "Move line or selection right" },
  } do
    local key, way, desc = direction.key, direction.way, direction.desc
    keys("n", key, function()
      require "mini.move"
      MiniMove.move_line(way)
    end, desc)
    keys("x", key, function()
      require "mini.move"
      MiniMove.move_selection(way)
    end, desc)
  end
end

return M
