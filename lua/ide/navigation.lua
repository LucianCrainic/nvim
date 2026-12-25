local M = {}

function M.setup()
  require("neo-tree").setup {
    close_if_last_window = true,
    popup_border_style = "rounded",
    enable_git_status = true,
    enable_diagnostics = true,
    default_component_configs = {
      indent = { with_expanders = true, expander_collapsed = "", expander_expanded = "" },
      icon = { folder_closed = "", folder_open = "", folder_empty = "󰜌" },
      git_status = {
        symbols = {
          added = "✚",
          modified = "",
          deleted = "✖",
          renamed = "󰁕",
          untracked = "",
          ignored = "◌",
          unstaged = "󰄱",
          staged = "",
          conflict = "",
        },
      },
    },
    sources = { "filesystem", "buffers", "git_status", "ide.test_tree" },
    source_selector = {
      winbar = true,
      sources = {
        { source = "filesystem", display_name = "󰉓 Files" },
        { source = "buffers", display_name = "󰈚 Bufs" },
        { source = "git_status", display_name = "󰊢 Git" },
        { source = "tests", display_name = "󰙨 Tests" },
      },
      content_layout = "center",
      tabs_layout = "equal",
      separator = { left = "▏", right = "▕" },
    },
    filesystem = {
      hijack_netrw_behavior = "disabled",
      bind_to_cwd = false,
      follow_current_file = { enabled = true, leave_dirs_open = false },
      use_libuv_file_watcher = true,
      filtered_items = {
        visible = true,
        hide_dotfiles = false,
        hide_gitignored = true,
        hide_ignored = true,
        hide_by_name = { ".DS_Store" },
        never_show = { ".git" },
      },
      window = {
        position = "left",
        width = 34,
        mappings = {
          ["H"] = "toggle_hidden",
          ["P"] = { "toggle_preview", config = { use_float = true, title = "File Preview" } },
        },
      },
    },
    git_status = {
      window = {
        position = "float",
        mappings = { ["A"] = "git_add_all", ["u"] = "git_unstage_file", ["r"] = "", ["c"] = "git_commit" },
      },
    },
    window = { position = "left", width = 34, popup = { border = "rounded" } },
    commands = {
      open_in_current_directory = function(state)
        local node = state.tree:get_node()
        local path = node and node:get_id()
        if path then
          require("neo-tree.command").execute { action = "show", source = "filesystem", position = "left", dir = path }
        end
      end,
    },
  }
end

function M.setup_keys()
  local keys = require("core.keys").map
  keys("n", "<leader>bb", function() require("telescope.builtin").buffers() end, "Find open buffers")
  keys("n", "<leader>bn", "<cmd>bnext<CR>", "Next buffer")
  keys("n", "<leader>bp", "<cmd>bprevious<CR>", "Previous buffer")
  keys("n", "<leader>bd", "<cmd>bdelete<CR>", "Close buffer with save prompt")
  keys("n", "<leader>br", "<cmd>BufferLinePick<CR>", "Pick buffer")
  keys("n", "<leader>bP", "<cmd>BufferLineTogglePin<CR>", "Pin or unpin buffer")
  keys("n", "<leader>bH", "<cmd>BufferLineMovePrev<CR>", "Move buffer left")
  keys("n", "<leader>bL", "<cmd>BufferLineMoveNext<CR>", "Move buffer right")
  for index = 1, 9 do
    keys("n", "<leader>b" .. index, "<cmd>BufferLineGoToBuffer " .. index .. "<CR>", "Go to buffer " .. index)
  end
  keys("n", "-", function() vim.cmd "Neotree filesystem reveal" end, "Open file explorer")
  keys("n", "<leader>eF", function() vim.cmd "Neotree filesystem reveal_force_cwd" end, "Explore workspace root")
  keys("n", "<leader>eg", function() vim.cmd "Neotree git_status position=float" end, "Open Git status tree")
  keys("n", "<leader>eb", function() vim.cmd "Neotree buffers position=float" end, "Browse open buffers")
  keys("n", "<leader>ut", function() require("ide.theme").toggle_transparency() end, "Toggle transparency")
  require("ide.search").setup_keys()
  require("ide.editing").setup_keys()
  require("ide.git").setup_keys()
end

return M
