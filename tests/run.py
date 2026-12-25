#!/usr/bin/env python3
"""Run the custom Neovim integration suite in disposable editor and project state."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
from fixtures import make_fixture

SUITES = ["languages", "workflows", "terminal"]


def run(command, *, cwd, env, log=None):
    result = subprocess.run(command, cwd=cwd, env=env, capture_output=True, text=True, timeout=160)
    output = result.stdout + result.stderr
    if log is not None:
        log.write_text(output, encoding="utf-8")
    print(output, end="", flush=True)
    if result.returncode:
        raise SystemExit(result.returncode)


def main(args, work):
    script_dir = Path(__file__).resolve().parent
    work = work.resolve()
    project = work / "project"
    make_fixture(project)
    (work / "cache").mkdir()
    (work / "state").mkdir()
    env = os.environ.copy()
    for key in ("NVIM", "VIMRUNTIME", "VIRTUAL_ENV", "PYTHONHOME"):
        env.pop(key, None)
    env.update({
        "XDG_CONFIG_HOME": str(args.config.resolve()),
        "XDG_DATA_HOME": str(args.data.resolve()),
        "XDG_STATE_HOME": str(work / "state"),
        "XDG_CACHE_HOME": str(work / "cache"),
        "NVIM_APPNAME": "nvim",
    })
    if args.strict:
        env["NVIM_TEST_REQUIRE_TOOLS"] = "1"
    if args.python_tools:
        venv = project / ".venv"
        run([sys.executable, "-m", "venv", str(venv)], cwd=project, env=env)
        run([
            str(venv / "bin" / "python"), "-m", "pip", "--disable-pip-version-check", "install",
            "robotcode[all]", "basedpyright", "ruff", "pytest", "debugpy",
        ], cwd=project, env=env, log=work / "fixture-tools.log")
    run([
        "cmake", "-S", ".", "-B", "build-debug", "-DCMAKE_BUILD_TYPE=Debug", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
    ], cwd=project, env=env, log=work / "configure.log")
    for suite in [name for name in ("languages", "workflows") if name in args.suite]:
        run([
            args.nvim, "--headless", "-i", "NONE", "-c", "lua dofile(" + json.dumps(str(script_dir / (suite + ".lua"))) + ")",
            "-c", "cquit!",  # Only reachable if the Lua suite returns without setting an exit status.
        ], cwd=project, env=env, log=work / f"{suite}.log")
    if "terminal" not in args.suite:
        return
    run([
        sys.executable, str(script_dir / "pty_smoke.py"), "--nvim", args.nvim,
        "--config", env["XDG_CONFIG_HOME"], "--data", env["XDG_DATA_HOME"],
        "--project", str(project), "--results", str(work / "pty"),
    ], cwd=project, env=env)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--nvim", default="nvim")
    parser.add_argument("--config", type=Path, default=Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")))
    parser.add_argument("--data", type=Path, default=Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local" / "share")))
    parser.add_argument("--work", type=Path, help="empty directory for retaining test fixtures and logs")
    parser.add_argument("--python-tools", action="store_true", help="install test tools in the disposable fixture environment")
    parser.add_argument("--strict", action="store_true", help="treat a missing language tool or parser as a failure")
    parser.add_argument("--suite", action="append", choices=SUITES, help="run one suite; repeat for more (default: all)")
    arguments = parser.parse_args()
    arguments.suite = arguments.suite or SUITES
    if arguments.work:
        arguments.work.mkdir(parents=True, exist_ok=True)
        if any(arguments.work.iterdir()):
            parser.error("--work must be empty")
        main(arguments, arguments.work)
    else:
        with tempfile.TemporaryDirectory(prefix="nvim-ide-test-") as temporary:
            main(arguments, Path(temporary))
