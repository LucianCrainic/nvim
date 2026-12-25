# Validation

The refactor was exercised on Apple Silicon macOS 26.6.2 with Neovim 0.12.6, using the configured plugins, local tools, and a disposable Git repository. The test runner creates its own editor state and fixtures. It uses the installed plugin and parser data selected by `--data`. Startup timings for the original and new configurations are in [PERFORMANCE.md](PERFORMANCE.md).

## Reproduce the checks

From the configuration directory, after following [DEPENDENCIES.md](DEPENDENCIES.md):

```sh
python3 tests/run.py --strict --python-tools --work /tmp/nvim-ide-validation
```

`--work` retains the generated repository, command logs, and terminal snapshots in an empty directory. `--python-tools` provisions a Python virtual environment inside the fixture. The command without `--strict` reports individual missing tools as skips. `--suite languages`, `--suite workflows` or `--suite terminal` runs one part. The terminal suite sends timed key presses and can time out on a busy machine, so run it alone. For an isolated editor profile, supply `--config` and `--data` with the parent directories that contain `nvim/`. The fixtures exercise real tasks and debuggers, so a supported C/C++ toolchain, CMake, Make, and Git are required.

## Language results

The headless suite passed 42 checks with all required tools installed.

| Stack | Verified behavior |
| --- | --- |
| C and C++ | Both filetypes and parsers, clangd attachment, definition and references, diagnostics for an unknown identifier, header and compile flags from a separate CMake build directory, source/header switching, and clang-format through Conform |
| Python | Parser, project-local interpreter selection, Basedpyright and Ruff attachment, type and lint diagnostics, and one hover provider |
| CMake and Make | NeoCMake attachment and Makefile recognition. The task suite also builds through both tools. |
| Robot Framework | RobotCode on `.robot` and `.resource`, Tree-sitter parsing after `Test Tags`, grammar colours for single-star headers, `GROUP`, `FOR` separators, Python conditions, item access, escapes and the Comments section, incremental repainting after a header is removed and restored, VSCode's semantic token styles, `gd` into a resource, keyword completion, Python library navigation, test symbols, and diagnostics for an unknown keyword |
| Dockerfile | Prefix and suffix forms of custom Dockerfile names, language server attachment, and invalid instruction diagnostics |
| Docker Compose | YAML server attachment and Compose schema selection for `compose.yaml` and `docker-compose.yml`. The validation shortcut also completed `docker compose config --quiet` on a valid sample without a running container. |
| GitLab CI | YAML server attachment, GitLab schema selection for the main file and a template under `.gitlab/ci/`, and a diagnostic for an invalid value, which proves that the schema loads |
| GitHub Actions | Workflow schema selection and actionlint diagnostics. The generic YAML fixture receives neither the workflow schema nor actionlint diagnostics. |
| YAML | Parser, server attachment, generic YAML schema isolation, and syntax errors in malformed YAML |
| Bash and POSIX shell | Bash and extensionless POSIX script recognition, bash-language-server attachment, and ShellCheck diagnostic publication |
| LaTeX | texlab attachment, Tectonic build on save with an error diagnostic, and the PDF preview server returning the built PDF. |
| Lua, JSON, TOML, Markdown | Language server attachment for each. Lua, TOML, and Markdown parsers were exercised by the fixture suite. |

## Workflow results

The headless workflow suite passed 19 checks. They covered WhichKey registration and filetype-local maps, CMake configure/build/CTest and native executable launch, a deliberate compiler failure with a navigable source entry in quickfix, an explicit Make target, Pytest nearest-class-method and project execution, Robot test selection and report generation with an argument file, and valid and invalid GitHub Actions validation through actionlint. A separate local fixture also passed Docker Compose configuration validation through the Overseer task. The suite hit and continued real breakpoints with debugpy, Apple lldb-dap, and RobotCode. The test tree was checked for discovery across Robot, pytest and CTest, cursor selection, jumping to source, running classes and suites with passed, failed and skipped results, and debugging Robot and CTest tests. Other checks cover nearest-test debugging, a parent suite's setup, a failing Python shim, and finding and resolving a real merge conflict. The deliberate invalid inputs produce task failure messages in a successful test run.

The terminal test uses Neovim's xterm-compatible TUI in a PTY. It exercises the gradient-logo dashboard at 42, 70, and 100 columns, opens the floating Noice command line, opens WhichKey by pressing Space, invokes a dashboard shortcut, selects Telescope file and text results, tests ignored-file search, and toggles Gruvbox transparency in both directions. It previews a replacement, confirms that cancelling leaves the file unchanged, and verifies a subsequent Apply on the disposable file. It also checks the rendered statusline and bufferline, Neo-tree workspace navigation, Git status, branch and commit pickers, a hunk preview, clangd-backed Blink completion and acceptance, floating terminal execution in the project root, reuse of a terminal session, and project session restoration. Direct C++ file startup bypasses the dashboard. The test records the displayed terminal grid and ANSI stream. Actual font rendering depends on the terminal's configured Nerd Font. A separate Robot terminal check exercised both bars at 48, 80 and 132 columns, verified semantic header highlighting, tested both transparency states, and used `gd` to jump to the suite keyword. A temporary Robot Framework-only `.env` resolved a Python library through Mason RobotCode. Robocop style diagnostics were verified both off by default and on with explicit project opt-in.

`checkhealth` found no deprecated Neovim APIs. Toolchain and provider warnings are reported separately from feature verification. A separate launch with Git and `find` on `PATH`, no clangd, and no Mason tools opened a C++ buffer and displayed the dependency notification without a Lua exception.

## Coverage limits

Linux installation and performance, remote or alternate native debugger adapters, actual workflow runs in GitHub or GitLab, and container runtime execution were outside this test run. Schema associations and local validation were exercised in Neovim. Individual server features such as rename, code actions, semantic tokens, and inlay hints depend on the language server and were not exhaustively replayed for every language.
