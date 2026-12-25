# Project workflows

Open a recent project with `Space pp` or select a directory with `Space pd`. Ordinary project actions use the root of the current file. `Space pr` explicitly sets the editor working directory to that root, which also changes the scope used by future session saves. Project switching keeps open buffers available. Use a separate Neovim process for independent workspaces.

## Build and debug C or C++

1. Open a file in a CMake project. Use `Space mc` to configure the project and create the compilation database. The default directory is `build`, and the default build type is `Debug`.
2. Use `Space mb` to build, `Space mT` for a named target, or `Space mk` to invoke the build tool's clean target. `Space mt` selects a build type and reconfigures. `Space md` selects another build directory and refreshes clangd's view of it.
3. For a Make project, `Space mb` runs the default target and `Space mM` prompts for a target. `Space ma` browses Overseer's discovered project tasks.
4. Use `Space mo` to inspect task output. `Space xq` opens the quickfix list and `Space xn` or `Space xp` jumps to a matching diagnostic.
5. Use `Space mr` to select an executable. To debug it, set a breakpoint with `Space db`, start with `Space dc`, and pick the executable built with debug symbols. `Space lH` switches between the implementation and header when clangd can locate both.
6. Use `Space tc` for CTest or `Space tC` to filter by a test name regex.

For a compiler configuration already supplied by a project, keep its `.clangd`, `CMakePresets.json`, and toolchain file in control. Selected build directories are scoped to this Neovim process. Add a `cmake.build_dir` setting below to persist a choice. `cmake.configure_preset` sets the configure preset, with an explicit binary directory selected by this configuration.

## Run Python and Robot tests

Save the file, put the cursor within a test, and press `Space tt`. `Space tf` runs the current test file and `Space tp` runs the project suite. The runner resolves the nearest pytest, Robot, or project marker and uses the project interpreter. Pytest supports test functions and test methods. Robot supports test/task headers in space-separated and pipe-separated files. An English test/task section header is needed for editor-side nearest-test selection.

With RobotCode installed, the editor uses `robotcode run` and honors its project config and selected profile. `Space ta` runs a saved Robot suite with an argument file. `Space tl`, `Space tr`, and `Space to` open the latest HTML log, HTML report, and XML output. Each run writes to a separate directory under Neovim's state directory so multiple runs can finish independently.

Running or debugging one Robot file starts from the outermost parent directory with an `__init__` file, so the parents' Suite Setup and Teardown apply. This needs Robot Framework 6.1.

## Browse, run and debug tests

`Space ts` opens the Tests tab of the sidebar, beside Files, Buffers and Git. It lists Robot, pytest and CTest tests of the current project and selects the test at the cursor. RobotCode, pytest and CTest do the discovery, so their own configuration decides what appears. Listing pytest tests imports the test modules. CTest needs a configured and built project.

| Key | Action |
| --- | --- |
| `Enter` | Go to the test, or expand and collapse a suite |
| `o`, `s`, `S` | Open the source in the window, a vertical or a horizontal split |
| `r` | Run the test, class, file, folder or framework under the cursor |
| `d` | Debug it. Set breakpoints with `Space db` first |
| `v` | Show or hide the output panel |
| `R` | Find tests again. Saving a test file does this too |
| `<`, `>` | Switch to the neighbouring sidebar tab |
| `?` | Show every key |

Icons show the latest result of each test, including runs started with `Space tt`, `Space tf` and the debugger. A suite shows a failure if any of its tests failed. `Space td` debugs the pytest or Robot test at the cursor without the tree.

## Configure a project

Place `.nvim-ide.json` in the relevant project root and include the sections you use. Tasks run only when selected from `Space mp`. Every task is an argument array with the executable first. Existing processes retain their working directory.

```json
{
  "cmake": {
    "build_dir": "build/dev",
    "build_type": "Debug",
    "configure_args": ["-DCMAKE_EXPORT_COMPILE_COMMANDS=ON"]
  },
  "make": { "args": ["-j4"] },
  "pytest": { "args": ["-q"] },
  "robot": {
    "suite": "tests/robot",
    "profile": "dev",
    "argumentfile": "tests/robot/arguments.txt",
    "args": ["--loglevel", "INFO"]
  },
  "tasks": {
    "Check Compose": ["docker", "compose", "config", "--quiet"],
    "Run app with flags": ["./build/dev/app", "--verbose"]
  }
}
```

Use `Space mv` to validate the current Dockerfile, Compose file, GitHub workflow, or YAML file. Local GitLab checks combine YAML lint and language-server schema validation. Use the GitLab CI lint page for full pipeline and remote-include evaluation.

Git actions are explicit. `Space gs` opens Git status, `Space gd` reviews diffs and conflicts, `Space ghs` stages a hunk, and `Space gc` prompts for a commit message for staged changes. The optional LazyGit application is available from `Space gg`.

## Resolve merge conflicts

A file with conflict markers is highlighted when it opens. `]x` and `[x` move between conflicts, `Space gxo` keeps ours, `Space gxt` theirs, `Space gxb` both and `Space gxn` neither. `Space gxl` lists the file's conflicts. `Space gm` opens every conflicted file in a three-way view, and `g?` there shows its keys. During a rebase, "ours" is the branch being rebased onto. `Space gM` reviews the current branch against the remote's default branch, like a merge request.
