local M = {}
function M.setup()
  local lint = require "lint"
  lint.linters_by_ft = {
    sh = { "shellcheck" },
    bash = { "shellcheck" },
    dockerfile = { "hadolint" },
    yaml = { "yamllint" },
    make = { "checkmake" },
  }
  local commands = {
    shellcheck = "shellcheck",
    hadolint = "hadolint",
    yamllint = "yamllint",
    checkmake = "checkmake",
    actionlint = "actionlint",
  }
  for name, command in pairs(commands) do
    local exe = command
    lint.linters[name].cmd = function()
      return require("languages.env").executable(require("core.project").root(0), exe) or exe
    end
  end
  local group = vim.api.nvim_create_augroup("IdeLint", { clear = true })
  vim.api.nvim_create_autocmd({ "BufWritePost", "BufReadPost", "InsertLeave" }, {
    group = group,
    callback = function()
      local names = lint.linters_by_ft[vim.bo.filetype] or {}
      names = vim.list_extend({}, names)
      local file = vim.api.nvim_buf_get_name(0):gsub("\\", "/")
      if vim.bo.filetype == "yaml" and file:match "/%.github/workflows/[^/]+%.ya?ml$" then
        table.insert(names, "actionlint")
      end
      local available = {}
      for _, name in ipairs(names) do
        local linter = lint.linters[name]
        if linter and require("languages.env").executable(require("core.project").root(0), commands[name]) then
          table.insert(available, name)
        end
      end
      if #available > 0 then lint.try_lint(available) end
    end,
  })
end
return M
