# Troubleshooting

| Symptom | Check |
| --- | --- |
| Missing symbols or navigation | Run `:checkhealth vim.lsp` in the buffer. For commands managed by Mason, check `Space am`. The server's capabilities vary by language |
| Python imports are wrong | Verify `.venv/bin/python`, the active environment and project marker. Use the project interpreter to install dependencies |
| Robot keywords or library imports are unresolved | Check `:checkhealth vim.lsp` and the selected project environment. Mason RobotCode uses that environment’s package directories. Use project-local RobotCode when libraries require a different Python version |
| Robot folds stop after Settings | Run `:TSInstall! robot` and reopen Neovim to pick up the configured Robot grammar |
| Robot colours differ from VSCode | `:Inspect` names the group under the cursor. `@lsp.type` groups come from RobotCode, so check that it is attached with `:checkhealth vim.lsp`. Without it, only the grammar colours apply, as in VSCode before RobotCode starts |
| The test tree is missing tests | A message in the tree shows the tool's error. Check that the framework runs in the project environment, and for CTest that the project is built. `R` searches again |
| "Unable to load schema" on a YAML file | The schema URL in `languages.lsp` moved or the network is down. `tests/run.py --suite languages` checks that each one loads |
| clangd can't find a header | Configure the intended target with `Space mc` and select the matching build directory with `Space md`. Check the entry for that translation unit in `compile_commands.json` |
| No parser or stale highlights | Run the parser bootstrap or `:TSUpdate`, then reopen the buffer. Files above the size cutoff use ordinary Vim syntax |
| Format action does nothing | `:ConformInfo` shows available formatters. `Space lf` formats explicitly |
| File search omits paths | Use the hidden or ignored variants in `Space f`. Text grep and replace require ripgrep |
| Telescope or completion native library is missing | Git, curl, Make and a C compiler cover the optional acceleration paths. Telescope and Blink can use Lua fallbacks |
| Missing icons | Select a Nerd Font in the terminal. `Space ut` changes the editor background and is independent of terminal opacity |
| Task or debugger failed | Check `Space mo`, `Space xq` or the debugger console `Space dd`. Use an executable built with debug symbols and an adapter compatible with the project's runtime |
| Config fails after updating | Restore the known lockfile and run `./scripts/bootstrap.sh plugins`. `nvim --clean` provides a recovery editor |
| Duplicate, shadowed or undocumented shortcut | Run `:IdeKeyAudit` in the affected buffer. Use `:checkhealth which-key` for plugin-level trigger checks and `:IdeKeyDocs` after mapping changes |

Neovim's health report also checks general providers. Missing Ruby, Perl, Node or Python **remote plugin hosts** matter when you use a plugin written for one of those hosts. CLI-based language servers and test runners are separate.

## Restore an earlier configuration

Close the running editors. Move the current config directory aside before extracting the previous archive, so leftover plugin specs cannot mix with the restored version. If `~/.config/nvim` is a symlink, perform the move and archive extraction in the symlink target's parent directory. The old lazy.nvim cache is separate from the new cache under Neovim's `ide/lazy` data path.
