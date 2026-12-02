# Architecture

This standalone configuration targets Neovim 0.12. `init.lua` sets the leaders, loads editor defaults, starts lazy.nvim, and registers the feature maps. Modules under `lua/plugins/` describe plugin dependencies and load boundaries. Modules under `lua/ide/` and `lua/languages/` own user workflows and language policy. `core.project` resolves workspace paths and reads optional project settings. Build, test and terminal actions use that root without changing the working directory of existing editor windows.

`core.keys` owns the shortcut registry. A mapping declares its modes, key, action, description, and optional filetypes together. WhichKey groups, the dashboard, the conflict audit, and the shortcut reference consume these declarations. Plugin-specific maps inside pickers and editor panels follow each plugin's own help surface. `Space` opens WhichKey. Native Vim movement, tabpages, and editing commands remain available. Insert and visual mappings are documented with their modes.

| Prefix | Owner |
| --- | --- |
| `a` | Actions and configuration |
| `b` | Buffers |
| `c` | Code actions and formatting |
| `d` | Debugging |
| `e` | Explorer |
| `f` | Find files and other objects |
| `g` | Git |
| `h` | Help and shortcut discovery |
| `l` | Language servers and symbols |
| `m` | Build and run |
| `p` | Projects |
| `q` | Sessions and quit |
| `r` | Search and replace |
| `s` | Search text |
| `t` | Tests |
| `u` | User interface |
| `v` | Terminals |
| `w` | Windows and tabpages |
| `x` | Diagnostics and quickfix |

Gruvbox, WhichKey and the base statusline load during startup. The dashboard can open from an empty startup or on demand. Telescope, Git views, DAP, task panels and terminals initialize at their entry points. LSP attaches from filetype and project metadata. The parser, lint, formatting and debug toolchains can be installed independently of the editor plugins. Project tools and native executables precede the Mason fallback.

The Git working tree contains the configuration and Lua plugin lock. User sessions, terminal processes, caches, tool installations and parser binaries live under Neovim standard paths. Configure and build actions are explicit, as are session restoration, file operations and Git writes. Project task definitions contain data and run only when selected.
