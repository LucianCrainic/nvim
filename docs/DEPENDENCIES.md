# Dependencies

| Layer | What to provide |
| --- | --- |
| Editor | Neovim 0.12+, Git 2.31+, and network access to clone the plugins on first use |
| Search | ripgrep for grep and replace. fd or fdfind is optional. Filename search can also use ripgrep, Git or the platform finder |
| Native components | Make and a C toolchain for Telescope's fzf sorter. The Lua sorter remains available without it |
| Appearance | A Nerd Font in the terminal for icons. Neovim's transparency uses the background defined by the terminal |
| Syntax | Tree-sitter CLI 0.26.1 or newer, tar, curl, and a C compiler. CLI 0.26.3 was used for validation |
| Language tools | Node and npm for npm servers, and Python with pip and venv for Python packages. Existing tools and project-local executables take precedence over Mason |
| Documents | Tectonic for LaTeX builds and the PDF preview. texlab and tex-fmt come from Mason. The previews open the system's default browser |
| Project execution | The relevant compiler, CMake/CTest or Make, Python with pytest, and Robot Framework in the project environment. Docker CLI and Compose are needed for Compose command validation |
| Debugging | Xcode's lldb-dap, PATH lldb-dap or Mason codelldb, and debugpy for Python. Python 3.14 was verified with debugpy 1.8.22 |
| Git application | LazyGit is optional. The built-in Git mappings, Gitsigns, Neo-tree and Diffview remain available |

On macOS, use Xcode Command Line Tools or an installed compiler. Linux requires the equivalent packages from the distribution or your toolchain. Tree-sitter can also be installed with `cargo install tree-sitter-cli --version 0.26.3 --locked`. The user-scoped `stdpath("data") .. "/ide/bin"` directory is appended to Neovim's PATH when present. System executables select themselves first.

## Bootstrap

```sh
./scripts/bootstrap.sh plugins
./scripts/bootstrap.sh parsers
./scripts/bootstrap.sh tools
```

The plugin step restores and verifies exact Git revisions in `lazy-lock.json`. Parser revisions follow the pinned nvim-treesitter plugin. Robot uses an explicit v1.5.0 grammar pin for support for `Test Tags` and `Keyword Tags`. Language tools come from the Mason registry or your existing PATH. Use your project lockfiles, version manager, or `:MasonInstall package@version` to pin tools whose versions matter to your project.

For native debugging with CodeLLDB on systems without an LLDB adapter, use `:MasonInstall codelldb`. For Robot projects, install the server and runner in the project interpreter so RobotCode can resolve local libraries and resources.

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install 'robotcode[languageserver,runner,debugger]' robotframework pytest
```

Install packages from your project's requirements instead when they already define these dependencies. Mason RobotCode is a fallback for projects without their own server executable.

Official installation references are available for [Neovim](https://neovim.io/doc/user/starting/), [Tree-sitter](https://github.com/nvim-treesitter/nvim-treesitter), [Mason](https://github.com/mason-org/mason.nvim), [ripgrep](https://github.com/BurntSushi/ripgrep), [fd](https://github.com/sharkdp/fd), and [RobotCode](https://github.com/robotcodedev/robotcode).
