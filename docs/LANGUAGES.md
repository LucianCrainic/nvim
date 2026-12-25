# Languages and development tools

Neovim's native LSP client uses nvim-lspconfig server definitions. Open `:checkhealth vim.lsp` to see enabled configurations and active clients. Server features differ: a language server does not necessarily implement every navigation, refactoring or semantic highlighting operation. Inlay hints are enabled when the server supports them. Treesitter parsers must be installed separately with `:TSInstall` and need the tree-sitter CLI and a C compiler; without a parser, Vim syntax remains available. Run `:TSUpdate` after updating parser definitions.

| Files | Servers and tools |
| --- | --- |
| C, C++ | clangd, clang-format, clang-tidy via clangd; codelldb or lldb-dap |
| Python | basedpyright for types and navigation, Ruff LSP for linting, Ruff formatter, debugpy |
| CMake | neocmakelsp, cmake-format |
| Make | Vim syntax, checkmake, make/quickfix tasks |
| Robot and resource | RobotCode LSP, debugger and test discovery; Robot Framework runner |
| Dockerfile | Docker language server, hadolint |
| Compose, YAML, GitLab CI, GitHub Actions | yaml-language-server, yamllint, explicit schemas |
| Shell | bash-language-server, ShellCheck, shfmt |
| Lua | lua-language-server, StyLua |
| JSON, TOML, Markdown | JSON language server, Taplo, Marksman; Prettier or Taplo formatting; live browser preview |
| LaTeX, BibTeX | texlab, Tectonic builds, tex-fmt formatting; PDF browser preview |

Use `<Space>lf` to format explicitly; `:ConformInfo` explains available formatters. Ruff owns Python linting and formatting; basedpyright owns type checking. Files are not automatically reformatted on save. clangd searches parent directories for `compile_commands.json`; configure CMake with `-DCMAKE_EXPORT_COMPILE_COMMANDS=ON`. For multiple build directories, provide a project `.clangd` with `CompileFlags: CompilationDatabase: <build-directory>`, or place a link to the selected compilation database in the project root. Project compiler flags and include paths belong in that database.

Robot files are coloured as in VSCode with RobotCode and Gruvbox Dark. `languages.robot_grammar` is a Lua port of the Robot rules in RobotCode's TextMate grammar. It colours section headers, settings, test and keyword names, keyword calls, arguments, variables with item access, escapes, documentation markup, `IF` and `WHILE` conditions and `${{ }}` Python expressions. When RobotCode attaches, its semantic tokens refine the same file with VSCode's styles, for example builtin keywords in italics and variable names in the foreground colour. The styles are resolved from the Gruvbox theme, RobotCode's scope mapping and its default font styles, and they live in `languages.robot_syntax`. Use `:Inspect` to see which group colours a character. Tree-sitter Robot v1.5.0 only provides folds and spell checking regions, because its grammar stops at syntax it does not know, such as single-star headers, nested variables and `GROUP`.

Press `gd` or `Space ld` on a keyword or variable to jump to its definition. Use `Space lr` for references and `Space ls` for file symbols.

Neovim prefers RobotCode in the project's `.venv`, `venv`, `.env`, or activated environment. If that environment contains only Robot Framework and its libraries, the Mason RobotCode server receives the selected interpreter's package directories through its own `PYTHONPATH`. Install `robotcode[languageserver]` inside the project if libraries require a different Python version from Mason's. RobotCode analysis still reports errors such as unknown keywords. Set `"robot": { "robocop": true }` in the project's `.nvim-ide.json` to opt into Robocop style diagnostics.

RobotCode profiles and `robot.toml` control project settings. See [project workflows](PROJECTS.md) for running tests and collecting reports. Set a breakpoint on a keyword line with `Space db`, then debug the test at the cursor with `Space td` or the whole suite file with `Space dc`. The debugger uses the project's interpreter when it has `robotcode[debugger]`. Otherwise it runs Mason's RobotCode with the project's packages first on its path, so the project's own Robot Framework version and libraries are debugged. Compiled libraries built for a different Python version than Mason's need `robotcode[debugger]` in the project environment.

## Documents

`.tex` files open as LaTeX. Saving a `.tex` buffer builds its document with Tectonic in the background, and the PDF is written beside the main file. A file containing `\documentclass` is its own document. A part loaded with `\input` or `\include` builds the main file in the nearest parent directory that has one, preferring a main file that names the part. A `% !TEX root = main.tex` comment in the first five lines overrides the search. A directory with `Tectonic.toml` runs `tectonic -X build` and uses the newest PDF under `build/`. A shared preamble that no document includes is not built on save. Tectonic errors and warnings become diagnostics on their lines, and overfull or underfull box warnings become hints. `Space oa` turns build on save off or on, and `Space ob` builds on demand.

texlab supplies completion, `gd` to labels, citations, macros and `\input` files, references and BibTeX formatting. It recognizes `\ref`-style commands only, so when it starts, Neovim scans the project's `.tex`, `.sty` and `.cls` files for macros such as `\newcommand{\secref}[1]{Section~\ref{#1}}`. Macros whose body uses a reference, `\label` or `\cite` command are passed to texlab, so completion, `gd` and unused label checks work inside them. Run `:lsp restart` after defining a new macro of this kind.

`Space op` previews the current document in the default browser. For LaTeX it builds the PDF if it is missing or stale, then opens a page served from `127.0.0.1` on a free port. The page reloads the PDF a moment after each rebuild, from any source including a terminal, Tectonic keeps the PDF document identifier stable across rebuilds, which PDF.js-based viewers such as Firefox's use to restore the previous page and zoom. For Markdown, live-preview.nvim renders the buffer and updates it while typing, without saving. Its server roots at the working directory so relative images resolve, and falls back to the file's directory for files outside it. `Space os` stops the preview server for the current document type.

YAML schemas are restricted to `.github/workflows/`, `.gitlab-ci.yml`, `*.gitlab-ci.yml`, `.gitlab/ci/`, and conventional Compose filenames. For GitLab templates elsewhere, add a first-line modeline `# yaml-language-server: $schema=https://gitlab.com/gitlab-org/gitlab-foss/-/raw/master/app/assets/javascripts/editor/schema/ci.json`; modelines can also override an automatic association. The GitLab `!reference` tag is recognized. Schemas require network access on first use and cannot replace server-side GitLab CI validation or `actionlint`; Compose files can be checked with `docker compose config`.

Debugging uses `<Space>dc` to launch, `<Space>db` for a breakpoint, and the `<Space>d` menu for stepping, watches and panels. Native launch prompts for an executable compiled with debug symbols. The prompt remembers the last executable. Python uses the project's virtual environment, or the first Python on PATH that starts, for the debuggee; the debugpy adapter must be installed separately. Debugger adapters and external tools are optional until their workflows are used.
