#!/usr/bin/env python3
"""Exercise the real Neovim TUI in a PTY with no third-party test dependencies."""

import argparse
import errno
import fcntl
import json
import os
import pty
import signal
import struct
import subprocess
import tempfile
import termios
import time
from pathlib import Path


class Editor:
    def __init__(self, *, nvim, cwd, env, socket, cols=100, rows=34, startup=()):
        self.nvim = nvim
        self.cwd = cwd
        self.env = env
        self.socket = socket
        self.cols, self.rows = cols, rows
        self.startup = startup
        self.output = bytearray()

    def __enter__(self):
        self.fd, slave = pty.openpty()
        self.set_size(self.cols, self.rows)
        os.set_blocking(self.fd, False)
        try:
            self.process = subprocess.Popen(
                [self.nvim, "--listen", str(self.socket), *self.startup],
                cwd=self.cwd, env=self.env, stdin=slave, stdout=slave, stderr=slave,
                start_new_session=True,
            )
        finally:
            os.close(slave)
        return self

    def __exit__(self, _exc_type, _exc, _traceback):
        if self.process.poll() is None:
            self.send(b"\x1b\x1c\x0e:qa!\r")
            deadline = time.monotonic() + 2
            while self.process.poll() is None and time.monotonic() < deadline:
                self.drain()
                time.sleep(0.03)
        if self.process.poll() is None:
            os.killpg(self.process.pid, signal.SIGTERM)
        try:
            self.process.wait(timeout=2)
        except subprocess.TimeoutExpired:
            os.killpg(self.process.pid, signal.SIGKILL)
            self.process.wait(timeout=2)
        self.drain()
        os.close(self.fd)

    def set_size(self, cols, rows):
        self.cols, self.rows = cols, rows
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        if hasattr(self, "process"):
            os.killpg(self.process.pid, signal.SIGWINCH)

    def drain(self):
        while True:
            try:
                data = os.read(self.fd, 65536)
            except BlockingIOError:
                return
            except OSError as error:
                if error.errno == errno.EIO:
                    return
                raise
            if not data:
                return
            self.output.extend(data)

    def send(self, keys):
        if isinstance(keys, str):
            keys = keys.encode()
        os.write(self.fd, keys)
        self.drain()

    def expr(self, expression):
        self.drain()
        result = subprocess.run(
            [self.nvim, "--server", str(self.socket), "--remote-expr", expression],
            cwd=self.cwd, env=self.env, capture_output=True, text=True, timeout=1,
        )
        self.drain()
        if result.returncode:
            raise RuntimeError(result.stderr.strip())
        return (result.stdout or result.stderr).rstrip("\r\n")

    def lua(self, expression):
        return self.expr("luaeval(" + "'" + expression.replace("'", "''") + "'" + ")")

    def until(self, probe, label, timeout=8):
        deadline = time.monotonic() + timeout
        last_error = None
        while time.monotonic() < deadline:
            try:
                value = probe()
                if value:
                    return value
            except (RuntimeError, subprocess.TimeoutExpired) as error:
                last_error = error
            if self.process.poll() is not None:
                break
            time.sleep(0.03)
        raise AssertionError(f"Timed out waiting for {label}. Last query error: {last_error}")

    def wait_ready(self):
        self.until(lambda: self.socket.exists() and self.expr("v:vim_did_enter") == "1", "VimEnter")
        uis = json.loads(self.lua("vim.json.encode(vim.api.nvim_list_uis())"))
        assert uis and uis[0]["width"] == self.cols and uis[0]["height"] == self.rows, uis

    def screen(self):
        # Query actual cells drawn by Neovim rather than reading a dashboard buffer.
        text = self.expr(
            'json_encode(map(range(1, &lines), {_, row -> '
            'trim(join(map(range(1, &columns), {_, col -> screenstring(row,col)}), ""), " ", 2)}))'
        )
        return "\n".join(json.loads(text))

    def screen_with(self, content):
        text = self.screen()
        return text if content in text else None

    def output_has(self, content):
        self.drain()
        return content in self.output

    def check_messages(self):
        messages = self.expr('execute("messages")')
        if any(fragment in messages for fragment in ("Error detected", "Failed to source", "Error executing lua", "E5108:")):
            raise AssertionError(messages)
        return messages


def run(args):
    args.config = args.config.resolve()
    args.data = args.data.resolve()
    args.project = args.project.resolve()
    args.results = args.results.resolve()
    args.results.mkdir(parents=True, exist_ok=True)
    for subdir in ("cache", "state"):
        (args.results / subdir).mkdir(exist_ok=True)
    env = os.environ.copy()
    env.pop("NVIM", None)
    env.pop("VIMRUNTIME", None)
    env.update({
        "XDG_CONFIG_HOME": str(args.config), "XDG_DATA_HOME": str(args.data),
        "XDG_CACHE_HOME": str(args.results / "cache"), "XDG_STATE_HOME": str(args.results / "state"),
        "NVIM_APPNAME": "nvim", "TERM": "xterm-256color", "COLORTERM": "truecolor",
        "NVIM_NOTTYFAST": "1",  # The PTY has no terminal emulator to answer startup probes.
        "SHELL": "/bin/sh",
        "NVIM_TEST_PROJECT_ROOT": str(args.project),
    })

    def save(name, value):
        (args.results / name).write_text(value + "\n", encoding="utf-8")

    # A short path is required by the Unix-domain socket size on macOS and Linux.
    with tempfile.TemporaryDirectory(prefix="nvqa.", dir="/tmp") as connection_directory:
        common = dict(nvim=args.nvim, cwd=args.project, env=env)
        dashboard = Editor(socket=Path(connection_directory) / "dashboard", **common)
        try:
            with dashboard as editor:
                editor.wait_ready()
                save("blank.txt", editor.screen())
                if not args.baseline:
                    editor.until(lambda: editor.screen_with(args.dashboard_label), "dashboard action")
                    editor.set_size(42, 24)
                    editor.until(lambda: editor.expr("&columns") == "42", "compact terminal resize")
                    compact = editor.until(lambda: editor.screen_with("Space ff"), "compact dashboard shortcut")
                    assert "╔╗╔" in compact and "╝╚╝" in compact, "compact dashboard clipped the logo"
                    assert "( o.o )" in compact and "( ^.^ )" in compact, "compact dashboard clipped the cats"
                    save("dashboard-compact.txt", compact)
                    editor.set_size(70, 28)
                    editor.until(lambda: editor.expr("&columns") == "70", "narrow terminal resize")
                    save("dashboard-narrow.txt", editor.until(
                        lambda: editor.screen_with(args.dashboard_label), "dashboard at 70 columns"))
                    editor.set_size(100, 34)
                    editor.until(lambda: editor.expr("&columns") == "100", "wide terminal resize")
                    wide = editor.until(lambda: editor.screen_with(args.dashboard_label), "dashboard at 100 columns")
                    assert "( o.o )" in wide and "( ^.^ )" in wide and "███╗" in wide, "wide dashboard lost the cats or logo"
                    save("dashboard-wide.txt", wide)
                    editor.send(" ")
                    save("which-key.txt", editor.until(lambda: editor.screen_with("+Search text"), "WhichKey menu"))
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.lua("tostring(require('which-key.state').state == nil)") == "true", "close WhichKey")
                    editor.send("f")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "dashboard Find files action")
                    editor.send(b"\x03")
                    editor.until(lambda: editor.expr("&filetype") == "alpha", "dashboard after closing picker")
                    editor.send(" ff")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "find files picker")
                    editor.send("include/arithmetic")
                    save("find-files.txt", editor.until(lambda: editor.screen_with("arithmetic.h"), "filename match"))
                    editor.send(b"\r")
                    editor.until(lambda: editor.expr('expand("%:t")') == "arithmetic.h", "opening selected file")
                    editor.send(" fI")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "hidden and ignored file picker")
                    editor.send("ignored-only")
                    save("ignored-files.txt", editor.until(lambda: editor.screen_with("ignored-only.txt"), "ignored filename match"))
                    editor.send(b"\x03")
                    editor.until(lambda: editor.expr("&filetype") != "TelescopePrompt", "close ignored file picker")
                    editor.send(" sg")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "live grep picker")
                    editor.send("PTY_GREP_TARGET")
                    save("live-grep.txt", editor.until(lambda: editor.screen_with("README.md"), "ripgrep match"))
                    editor.send(b"\r")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "opening grep result")
                    normal_bg = "vim.inspect(vim.api.nvim_get_hl(0,{name='Normal',link=false}).bg)"
                    assert editor.lua(normal_bg) == "nil", "Normal starts with an opaque background"
                    editor.send(" ut")
                    editor.until(lambda: editor.lua(normal_bg) != "nil", "opaque theme toggle")
                    editor.send(" ut")
                    editor.until(lambda: editor.lua(normal_bg) == "nil", "transparent theme toggle")
                    normal = editor.until(lambda: editor.screen_with("NORMAL"), "global statusline")
                    assert "arithmetic.h" in normal.splitlines()[0] and "README.md" in normal.splitlines()[0], "bufferline lost opened buffers"
                    save("normal-window.txt", normal)
                    editor.send(":")
                    floating_cmdline = (
                        "tostring(vim.iter(vim.api.nvim_list_wins()):any(function(win) "
                        "return vim.api.nvim_win_get_config(win).relative ~= '' "
                        "and vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'noice' end))"
                    )
                    editor.until(lambda: editor.lua(floating_cmdline) == "true", "floating command line")
                    save("cmdline-popup.txt", editor.until(lambda: editor.screen_with("Cmdline"), "drawn command line popup"))
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.lua(floating_cmdline) == "false", "close floating command line")
                    editor.send(" bp")
                    editor.until(lambda: editor.expr('expand("%:t")') == "arithmetic.h", "previous buffer")
                    editor.send(" bn")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "next buffer")
                    editor.send(" ee")
                    editor.until(lambda: editor.expr("&filetype") == "neo-tree", "open file explorer")
                    save("explorer.txt", editor.until(lambda: editor.screen_with("CMakeLists.txt"), "project file explorer"))
                    editor.send(" ee")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "close file explorer")
                    editor.send(" gs")
                    save("git-status.txt", editor.until(lambda: editor.screen_with("Git status"), "Git status window"))
                    editor.send("q")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "close Git status window")
                    branch_command = ["git", "symbolic-ref", "--short", "HEAD"]
                    head_branch = subprocess.check_output(branch_command, cwd=args.project, text=True)
                    editor.send(" gb")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "Git branch picker")
                    editor.send("fixture-review")
                    save("git-branches.txt", editor.until(lambda: editor.screen_with("fixture-review"), "Git branch result"))
                    editor.send(b"\x04\r")  # The picker must not delete or switch branches.
                    editor.until(lambda: editor.expr("&filetype") != "TelescopePrompt", "close read-only Git branch picker")
                    assert subprocess.check_output(branch_command, cwd=args.project, text=True) == head_branch
                    subprocess.run(["git", "show-ref", "--verify", "--quiet", "refs/heads/fixture-review"], cwd=args.project, check=True)
                    editor.send(" gl")
                    editor.until(lambda: editor.expr("&filetype") == "TelescopePrompt", "Git commit picker")
                    save("git-commits.txt", editor.until(lambda: editor.screen_with("Initial fixture"), "Git commit result"))
                    editor.send(b"\r")
                    editor.until(lambda: editor.expr("&filetype") != "TelescopePrompt", "close read-only Git commit picker")
                    assert subprocess.check_output(branch_command, cwd=args.project, text=True) == head_branch
                    editor.send("Gopty fixture hunk")
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.expr("mode(1)") == "n", "leave insert mode")
                    editor.until(lambda: editor.lua("tostring(#(require('gitsigns').get_hunks() or {}) > 0)") == "true", "inline Git hunk")
                    editor.send(" ghp")
                    editor.until(lambda: editor.lua("tostring(vim.iter(vim.api.nvim_list_wins()):any(function(w) return vim.api.nvim_win_get_config(w).relative ~= '' end))") == "true", "Git hunk preview")
                    save("git-hunk.txt", editor.screen())
                    editor.send(b"gg:edit!\r")
                    editor.until(lambda: editor.expr("&modified") == "0", "reset the in-memory fixture change")
                    editor.send(b"/PTY_GREP_TARGET\r sr")
                    editor.until(lambda: editor.expr("&filetype") == "grug-far", "open replacement preview")
                    editor.until(lambda: editor.lua(
                        "tostring(vim.iter(vim.api.nvim_buf_get_lines(0,0,-1,false)):any("
                        "function(line) return line:find('README.md',1,true) ~= nil end))"
                    ) == "true", "replacement preview includes the matched file")
                    save("replace-preview.txt", editor.screen())
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.expr("mode(1)") == "n", "leave replacement prompt insert mode")
                    document = args.project / "README.md"
                    original = document.read_bytes()
                    editor.lua(
                        "(function() local grug = require('grug-far').get_instance(vim.api.nvim_get_current_buf()); "
                        "grug:update_input_values({replacement='PTY_REPLACED_TARGET'}); return true end)()"
                    )
                    replacement_ready = (
                        "require('grug-far').get_instance(vim.api.nvim_get_current_buf())"
                        ":get_status_info().inputs.replacement == 'PTY_REPLACED_TARGET'"
                    )
                    editor.until(lambda: editor.lua(f"tostring({replacement_ready})") == "true", "replacement input update")
                    editor.send(r"\r")
                    confirmation = "Apply the previewed changes?"
                    editor.until(lambda: editor.expr("getline(1)") == confirmation, "replacement confirmation")
                    save("replace-confirm.txt", editor.until(lambda: editor.screen_with(confirmation), "render replacement confirmation"))
                    editor.send(b"\r")
                    editor.until(lambda: editor.expr("&filetype") == "grug-far", "cancel replacement")
                    assert document.read_bytes() == original, "cancelling replacement changed the file"
                    try:
                        editor.send(r"\r")
                        editor.until(lambda: editor.expr("getline(1)") == confirmation, "replacement confirmation after cancellation")
                        editor.send("y")
                        editor.until(lambda: editor.expr("&filetype") == "grug-far", "return to the replace preview")
                        editor.until(lambda: b"PTY_REPLACED_TARGET" in document.read_bytes(), "apply confirmed replacement")
                    finally:
                        document.write_bytes(original)
                    editor.send(b":q\r")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "close replacement preview")
                    editor.send(" vf")
                    editor.until(lambda: editor.expr("&buftype") == "terminal", "floating terminal")
                    terminal = editor.expr("bufnr()")
                    editor.send(b'''test "$PWD" = "$NVIM_TEST_PROJECT_ROOT" && printf 'PTY_TERMINAL_OK\\n'\r''')
                    editor.until(lambda: editor.expr(
                        'index(map(getline(1,"$"), {_, line -> trim(line)}), "PTY_TERMINAL_OK") >= 0'
                    ) == "1", "shell command output in the project root")
                    save("terminal.txt", editor.screen())
                    # The TUI distinguishes an Escape key from an escape-prefixed terminal sequence.
                    editor.send(b"\x1b")
                    time.sleep(0.08)
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.expr("mode(1)") == "nt", "leave terminal input mode")
                    editor.send(" vf")
                    editor.until(lambda: editor.expr("&buftype") != "terminal", "hide floating terminal")
                    editor.send(" vf")
                    editor.until(lambda: editor.expr("bufnr()") == terminal, "reuse floating terminal session")
                    if editor.expr("mode(1)") != "t":
                        editor.send("i")
                    editor.send(b"exit\r")
                    editor.until(lambda: editor.expr("&buftype") != "terminal", "exit floating terminal")
                    editor.send(" qs")
                    editor.until(lambda: editor.lua("tostring(vim.uv.fs_stat(require('persistence').current()) ~= nil)") == "true", "write session")
                save("blank-messages.txt", editor.check_messages())
        finally:
            (args.results / "blank.ansi").write_bytes(dashboard.output)

        direct = {**common, "env": {**env, "XDG_STATE_HOME": str(args.results / "direct-state")}}
        opening = Editor(socket=Path(connection_directory) / "open", startup=("src/main.cpp",), **direct)
        try:
            with opening as editor:
                editor.wait_ready()
                editor.until(lambda: editor.expr('expand("%:t")') == "main.cpp", "opening command-line file")
                assert editor.expr("&filetype") == "cpp", "command-line filetype is not cpp"
                assert args.dashboard_label not in editor.screen(), "dashboard appeared over a command-line file"
                save("open-cpp.txt", editor.screen())
                tool = "require('languages.env').executable(vim.uv.cwd(), 'clangd')"
                if not args.baseline and editor.lua(f"tostring({tool} ~= nil)") == "true":
                    editor.until(lambda: editor.lua(
                        "tostring(#vim.lsp.get_clients({bufnr=0, name='clangd'}) > 0)"
                    ) == "true", "clangd to attach")
                    editor.lua(
                        "(function() local line='  const int value = ans'; "
                        "vim.api.nvim_buf_set_lines(0, 2, 3, true, {line}); "
                        "vim.api.nvim_win_set_cursor(0, {3, #line - 1}); return true end)()"
                    )
                    editor.send(b"a\x00")  # The Blink menu can be opened explicitly with Ctrl-Space.
                    editor.until(lambda: editor.lua(
                        "tostring(require('blink.cmp').is_menu_visible() and vim.iter(require('blink.cmp').get_items()):any("
                        "function(item) return item.source_id == 'lsp' and vim.trim(item.label) == 'answer' end))"
                    ) == "true", "clangd-backed Blink completion")
                    save("completion.txt", editor.screen())
                    editor.send(b"\x19")  # Blink default: accept selected completion with Ctrl-Y.
                    editor.until(lambda: "answer" in editor.expr("getline(3)"), "accept completion")
                    editor.send(b"\x1b")
                    editor.until(lambda: editor.expr("mode(1)") == "n", "leave completion insert mode")
                save("open-messages.txt", editor.check_messages())
        finally:
            (args.results / "open.ansi").write_bytes(opening.output)

        if not args.baseline:
            restoring = Editor(socket=Path(connection_directory) / "restore", **common)
            try:
                with restoring as editor:
                    editor.wait_ready()
                    editor.until(lambda: editor.screen_with(args.dashboard_label), "dashboard before restoring session")
                    editor.send(" qr")
                    editor.until(lambda: editor.expr('expand("%:t")') == "README.md", "project session restoration")
                    save("restored-session.txt", editor.screen())
            finally:
                (args.results / "restore.ansi").write_bytes(restoring.output)

    print(f"PASS: PTY startup, direct file startup{' and interactive interface' if not args.baseline else ''}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--nvim", default="nvim")
    parser.add_argument("--config", required=True, type=Path, help="XDG_CONFIG_HOME containing nvim/")
    parser.add_argument("--data", required=True, type=Path, help="XDG_DATA_HOME containing nvim/")
    parser.add_argument("--project", required=True, type=Path, help="path created with fixtures.py")
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--dashboard-label", default="Space ff")
    parser.add_argument("--baseline", action="store_true", help="only verify the unrefactored config opens")
    run(parser.parse_args())
