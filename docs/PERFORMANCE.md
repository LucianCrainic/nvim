# Startup performance

Measured on Apple Silicon with macOS 26.6.2 and Neovim 0.12.6. Each configuration used its own plugin and tool data, with plugins already installed. Both used the same working directory, terminal type, and tiny C fixture. Each case started with empty Neovim state and cache directories, followed by seven repeat launches. The OS filesystem cache was shared.

| Startup case | Previous first | Current first | Previous warm median (range) | Current warm median (range) |
| --- | ---: | ---: | ---: | ---: |
| No arguments | 93.6 ms | 42.2 ms | 27.9 ms (26.9–35.0) | 21.7 ms (21.3–22.3) |
| Open `main.c` | 160.1 ms | 122.3 ms | 61.8 ms (58.8–63.8) | 60.8 ms (58.5–62.3) |

These are headless `--startuptime` measurements at the `NVIM STARTED` marker. They exclude TUI drawing and the time for clangd to finish attaching or indexing. A clean install and restore of all 34 pinned plugins took 9.0 seconds on the same host and network. Tree-sitter and Mason provisioning were run separately.

To reproduce, use the same installed plugin sets, start each case with separate XDG state and cache directories, and run from the same directory with the same fixture.

```sh
nvim --headless --startuptime blank.log '+qa!'
nvim --headless --startuptime code.log main.c '+qa!'
```

The blank session skips language tooling. Telescope, Git views, task panels, terminals, and DAP load when used. Text search uses ripgrep with ignore rules by default. For files over 1 MiB, the editor skips Tree-sitter highlighting and the indent guide renderer. Compiler output, linting, and task execution use background processes.
