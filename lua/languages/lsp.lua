local M = {}
local env = require "languages.env"

local missing_notified = {}
local function available_root(name, markers)
  return function(buf, on_dir)
    local root = vim.fs.root(buf, markers) or require("core.project").root(buf)
    if env.executable(root, name) then
      on_dir(root)
    elseif not missing_notified[name] then
      missing_notified[name] = true
      vim.schedule(
        function()
          vim.notify(name .. " not found; install it in the project environment or with Mason", vim.log.levels.WARN)
        end
      )
    end
  end
end

local function local_command(name, args)
  return function(dispatchers, config)
    local executable = env.executable(config.root_dir, name)
    if not executable then
      vim.schedule(
        function()
          vim.notify(name .. " not found; install it in the project environment or with Mason", vim.log.levels.WARN)
        end
      )
      return nil
    end
    return vim.lsp.rpc.start(vim.list_extend({ executable }, args or {}), dispatchers)
  end
end

function M.setup()
  -- Append Mason so a system tool never silently replaces a selected toolchain.
  require("mason").setup { PATH = "append", ui = { border = "rounded" } }
  local capabilities = require("blink.cmp").get_lsp_capabilities {
    textDocument = { foldingRange = { dynamicRegistration = false, lineFoldingOnly = true } },
  }
  vim.lsp.config("*", { capabilities = capabilities })
  vim.lsp.config("clangd", {
    root_dir = available_root("clangd", { "compile_commands.json", "compile_flags.txt", ".clangd", ".git" }),
    cmd = function(dispatchers, config)
      local executable = env.executable(config.root_dir, "clangd")
      if not executable then
        vim.schedule(function() vim.notify("clangd not found", vim.log.levels.WARN) end)
        return nil
      end
      local args = { executable, "--background-index", "--clang-tidy" }
      local project = require "core.project"
      local build = project.build_directory and project.build_directory(config.root_dir)
      if build and vim.fn.filereadable(vim.fs.joinpath(build, "compile_commands.json")) == 1 then
        table.insert(args, "--compile-commands-dir=" .. build)
      end
      return vim.lsp.rpc.start(args, dispatchers)
    end,
  })
  vim.lsp.config("basedpyright", {
    root_dir = available_root(
      "basedpyright-langserver",
      { "pyrightconfig.json", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", "Pipfile", ".git" }
    ),
    cmd = local_command("basedpyright-langserver", { "--stdio" }),
    before_init = function(_, config)
      local python = env.python(config.root_dir)
      if python then
        config.settings = vim.tbl_deep_extend("force", config.settings or {}, { python = { pythonPath = python } })
      end
    end,
    settings = { basedpyright = { analysis = { diagnosticMode = "openFilesOnly" } } },
  })
  vim.lsp.config("ruff", {
    root_dir = available_root("ruff", { "pyproject.toml", "ruff.toml", ".ruff.toml", ".git" }),
    cmd = local_command("ruff", { "server" }),
    on_attach = function(client) client.server_capabilities.hoverProvider = false end,
  })
  vim.lsp.config("dockerls", { root_markers = { ".nvim-ide.json", ".git" }, workspace_required = false })
  vim.lsp.config("lua_ls", {
    settings = {
      Lua = {
        runtime = { version = "LuaJIT" },
        diagnostics = { globals = { "vim" } },
        workspace = { checkThirdParty = false },
      },
    },
  })
  vim.lsp.config("yamlls", {
    settings = {
      yaml = {
        schemaStore = { enable = false, url = "" },
        keyOrdering = false,
        customTags = { "!reference sequence" },
        schemas = {
          ["https://www.schemastore.org/github-workflow.json"] = {
            "/.github/workflows/*.yml",
            "/.github/workflows/*.yaml",
          },
          -- SchemaStore only links to GitLab's own schema, so use that file directly.
          ["https://gitlab.com/gitlab-org/gitlab-foss/-/raw/master/app/assets/javascripts/editor/schema/ci.json"] = {
            "**/.gitlab-ci.yml",
            "**/.gitlab-ci.yaml",
            "**/*.gitlab-ci.yml",
            "**/*.gitlab-ci.yaml",
            "**/.gitlab/ci/**/*.yml",
            "**/.gitlab/ci/**/*.yaml",
          },
          ["https://raw.githubusercontent.com/compose-spec/compose-spec/master/schema/compose-spec.json"] = {
            "**/compose.yml",
            "**/compose.yaml",
            "**/compose.*.yml",
            "**/compose.*.yaml",
            "**/docker-compose.yml",
            "**/docker-compose.yaml",
            "**/docker-compose.*.yml",
            "**/docker-compose.*.yaml",
          },
        },
      },
    },
  })
  vim.lsp.config("robotcode", require("languages.robot").lsp_config())
  vim.lsp.config("texlab", require("languages.latex").lsp_config())
  local servers = {
    "clangd",
    "basedpyright",
    "ruff",
    "neocmake",
    "bashls",
    "lua_ls",
    "yamlls",
    "dockerls",
    "jsonls",
    "taplo",
    "marksman",
    "texlab",
    "robotcode",
  }
  for _, name in ipairs(servers) do
    vim.lsp.enable(name)
  end
  local group = vim.api.nvim_create_augroup("IdeLspAttach", { clear = true })
  vim.api.nvim_create_autocmd("LspAttach", {
    group = group,
    callback = function(event)
      local client = vim.lsp.get_client_by_id(event.data.client_id)
      if client and client:supports_method "textDocument/inlayHint" then
        pcall(vim.lsp.inlay_hint.enable, true, { bufnr = event.buf })
      end
    end,
  })
end

return M
