# Languages and development tools

Neovim's native LSP client uses nvim-lspconfig server definitions. Open `:checkhealth vim.lsp` to see enabled configurations and active clients. Server features differ: a language server does not necessarily implement every navigation, refactoring or semantic highlighting operation. Inlay hints are enabled when the server supports them. Treesitter parsers must be installed separately with `:TSInstall` and need the tree-sitter CLI and a C compiler; without a parser, Vim syntax remains available. Run `:TSUpdate` after updating parser definitions.

| Files | Servers and tools |
| --- | --- |
| C, C++ | clangd, clang-format, clang-tidy via clangd; codelldb or lldb-dap |
| Python | basedpyright for types and navigation, Ruff LSP for linting, Ruff formatter, debugpy |
| CMake | neocmakelsp, cmake-format |
| Make | Vim syntax, checkmake, make/quickfix tasks |
| Robot and resource | RobotCode LSP; Robot Framework runner |
| Dockerfile | Docker language server, hadolint |
| Compose, YAML, GitLab CI, GitHub Actions | yaml-language-server, yamllint, explicit schemas |
| Shell | bash-language-server, ShellCheck, shfmt |
| Lua | lua-language-server, StyLua |
| JSON, TOML, Markdown | JSON language server, Taplo, Marksman; Prettier or Taplo formatting |

Use `<Space>lf` to format explicitly; `:ConformInfo` explains available formatters. Ruff owns Python linting and formatting; basedpyright owns type checking. Files are not automatically reformatted on save. clangd searches parent directories for `compile_commands.json`; configure CMake with `-DCMAKE_EXPORT_COMPILE_COMMANDS=ON`. For multiple build directories, provide a project `.clangd` with `CompileFlags: CompilationDatabase: <build-directory>`, or place a link to the selected compilation database in the project root. Project compiler flags and include paths belong in that database.

Robot files use Tree-sitter Robot v1.5.0 and RobotCode semantic tokens. Press `gd` or `Space ld` on a keyword or variable to jump to its definition. Use `Space lr` for references and `Space ls` for file symbols.

Neovim prefers RobotCode in the project's `.venv`, `venv`, `.env`, or activated environment. If that environment contains only Robot Framework and its libraries, the Mason RobotCode server receives the selected interpreter's package directories through its own `PYTHONPATH`. Install `robotcode[languageserver]` inside the project if libraries require a different Python version from Mason's. RobotCode analysis still reports errors such as unknown keywords. Set `"robot": { "robocop": true }` in the project's `.nvim-ide.json` to opt into Robocop style diagnostics.

RobotCode profiles and `robot.toml` control project settings. See [project workflows](PROJECTS.md) for running tests and collecting reports. For debugging, install the `debugger` extra in the project environment, set a breakpoint on a keyword line with `Space db`, and start the current suite with `Space dc`.

YAML schemas are restricted to `.github/workflows/`, `.gitlab-ci.yml`, `.gitlab/ci/`, and conventional Compose filenames. For GitLab templates elsewhere, add a first-line modeline `# yaml-language-server: $schema=https://json.schemastore.org/gitlab-ci.json`; modelines can also override an automatic association. The GitLab `!reference` tag is recognized. Schemas require network access on first use and cannot replace server-side GitLab CI validation or `actionlint`; Compose files can be checked with `docker compose config`.

Debugging uses `<Space>dc` to launch, `<Space>db` for a breakpoint, and the `<Space>d` menu for stepping, watches and panels. Native launch prompts for an executable compiled with debug symbols. Python uses the selected project interpreter for the debuggee; the debugpy adapter must be installed separately. Debugger adapters and external tools are optional until their workflows are used.
