#!/usr/bin/env python3
"""Create a disposable multi-language repository for Neovim integration checks."""

import argparse
import subprocess
from pathlib import Path
from textwrap import dedent


FILES = {
    ".gitignore": "build*/\n.venv/\n.cache/\n__pycache__/\nignored-only.txt\n",
    ".hidden-fixture": "visible-with-hidden-only\n",
    "ignored-only.txt": "visible-with-no-ignore-only\n",
    ".nvim-ide.json": '{"cmake":{"build_dir":"build-debug"}}\n',
    "paper/main.tex": "\\documentclass{article}\n\\newcommand{\\secref}[1]{Section~\\ref{#1}}\n\\begin{document}\n\\section{Intro}\\label{sec:intro}\nSee \\ref{sec:intro} and \\secref{sec:chapter}.\n\\input{chapters/intro}\n\\end{document}\n",
    "paper/chapters/intro.tex": "\\section{Chapter}\\label{sec:chapter}\nIncluded chapter.\n",
    "README.md": "# Sample project\n\nTODO: search this marker PTY_GREP_TARGET.\n\n```python\nprint(42)\n```\n",
    "CMakeLists.txt": """
        cmake_minimum_required(VERSION 3.15)
        project(NeovimFixture LANGUAGES C CXX)
        add_library(math_core src/arithmetic.c)
        target_include_directories(math_core PUBLIC include)
        target_compile_definitions(math_core PRIVATE BASE_VALUE=40)
        add_executable(check_math src/main.cpp)
        target_link_libraries(check_math PRIVATE math_core)
        add_executable(should_fail EXCLUDE_FROM_ALL src/invalid.c)
        enable_testing()
        add_test(NAME arithmetic COMMAND check_math)
    """,
    ".clang-format": "BasedOnStyle: LLVM\nIndentWidth: 2\n",
    ".clang-tidy": "Checks: '-*,bugprone-*'\n",
    "include/arithmetic.h": """
        #pragma once
        #ifdef __cplusplus
        extern "C" {
        #endif
        int answer(int increment);
        #ifdef __cplusplus
        }
        #endif
    """,
    "src/arithmetic.c": """
        #include "arithmetic.h"
        int answer(int increment) { return BASE_VALUE + increment; }
    """,
    "src/main.cpp": """
        #include "arithmetic.h"
        int main() {
          const int value = answer(2);
          return value == 42 ? 0 : 1;
        }
    """,
    "src/invalid.c": "int invalid(void) { return missing_symbol; }\n",
    "make-example/Makefile": "all:\n\t@printf 'MAKE_FIXTURE_OK\\n'\n\nclean:\n\t@true\n",
    "pyproject.toml": """
        [project]
        name = "nvim-ide-fixture"
        version = "0.1.0"
        requires-python = ">=3.10"

        [tool.ruff]
        line-length = 88

        [tool.pytest.ini_options]
        pythonpath = ["."]
        testpaths = ["pytests"]
    """,
    "pytests/test_sample.py": """
        def square(value: int) -> int:
            return value * value


        class TestMath:
            def test_square(self):
                assert square(4) == 16


        def test_zero():
            assert square(0) == 0
    """,
    "invalid.py": "import os\n\nwrong: int = 'type mismatch'\n\nassert nonexistent\n",
    "robot.toml": """
        paths = ["robot"]
        python-path = ["robot"]
        output-dir = "build-robot"

        [profiles.smoke]
        log-level = "TRACE"
    """,
    "robot/demo.resource": """
        *** Variables ***
        ${LOCAL_VALUE}    42

        *** Keywords ***
        Fixture Value
            RETURN    ${LOCAL_VALUE}
    """,
    "robot/library.py": """
        def say_hello() -> str:
            return "hello"
    """,
    "robot/pass.robot": """
        *** Settings ***
        Resource    demo.resource
        Library     library.py
        Test Tags   smoke    editor
        *** Test Cases ***
        Uses A Resource
            ${number}=    Fixture Value
            Should Be Equal As Integers    ${number}    42

        Uses A Python Library
            ${word}=    Say Hello
            Should Be Equal    ${word}    hello
    """,
    # A project of its own: a parent suite's setup must apply to tests run one at a time.
    "suites/robot.toml": 'output-dir = "results"\n',
    "suites/cases/__init__.robot": """
        *** Settings ***
        Suite Setup    Set Global Variable    ${READY}    yes
    """,
    "suites/cases/outcomes.robot": """
        *** Test Cases ***
        Needs [parent] Setup?
            Should Be Equal    ${READY}    yes

        Fails On Purpose
            Fail    expected

        Skips On Purpose
            Skip    expected
    """,
    "robot_errors/invalid.robot": """
        *** Test Cases ***
        Unknown Keyword
            This Keyword Does Not Exist
    """,
    "robot/arguments.txt": "--loglevel\nDEBUG\n",
    # Outside robot.toml's paths, so the Robot workflow checks never run it.
    "robot_syntax/colours.robot": """
        * Settings
        Documentation     Uses *bold* text
        Library           Collections    AS    Coll

        *** Variables ***
        ${PATH}           %{HOME}/data\\\\dir
        @{ITEMS}          a    b

        *** Test Cases ***
        Loops
            GROUP    Named
                FOR    ${i}    IN RANGE    3
                    IF    $i > 1 and ${i} != 2
                        Log    ${ITEMS}[0]    # trailing comment
                    END
                END
            END
            ${value}=    Set Variable    ${{ len($ITEMS) }}

        *** Comments ***
        Free text
    """,
    "Dockerfile.custom": "FROM alpine:3.22\nRUN printf 'fixture\\n'\n",
    "build.container.Dockerfile": "FROM alpine:3.22\nCMD [\"true\"]\n",
    "Dockerfile.invalid": "FROM alpine:3.22\nNOTANINSTRUCTION broken\n",
    "compose.yaml": "services:\n  fixture:\n    image: alpine:3.22\n    command: ['true']\n",
    "docker-compose.yml": "services:\n  fixture:\n    image: alpine:3.22\n    bogus_key: true\n",
    ".gitlab-ci.yml": "build:\n  script:\n    - make\n",
    ".gitlab/ci/invalid.yml": "build:\n  script: make\n  retry: many\n",
    ".gitlab/ci/template.yaml": ".fixture:\n  script: ['true']\n",
    ".github/workflows/test.yml": """
        name: Fixture
        on: [push]
        jobs:
          smoke:
            runs-on: ubuntu-latest
            steps:
              - run: echo ok
    """,
    ".github/workflows/invalid.yml": "name: Broken\non: [push]\njobs:\n  no-runner:\n    steps:\n      - unsupported: 1\n",
    "config/generic.yaml": "generic:\n  arbitrary_key: true\n  steps: [one, two]\n",
    "config/invalid.yaml": "broken: [unterminated\n",
    "scripts/hello.bash": "#!/usr/bin/env bash\nmessage=hello\nprintf '%s\\n' \"$message\"\n",
    "scripts/posix": "#!/bin/sh\nmessage=portable\nprintf '%s\\n' \"$message\"\n",
    "scripts/invalid.sh": "#!/bin/sh\necho $UNDEFINED_VARIABLE\n",
    "config/config.lua": "local settings={enabled=true}\nreturn settings\n",
    "config/data.json": '{"name":"fixture","count":1}\n',
    "config/data.toml": 'name="fixture"\ncount=1\n',
    "scripts/debug_value.py": """
        def main():
            value = 40
            value += 2
            assert value == 42


        if __name__ == "__main__":
            main()
    """,
}


def make_fixture(root, git=True):
    root.mkdir(parents=True, exist_ok=False)
    for relative, content in FILES.items():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(dedent(content).lstrip("\n"), encoding="utf-8")
    if git:
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        # Disable hooks and signing only for the disposable fixture command.
        subprocess.run(["git", "add", "--all"], cwd=root, check=True)
        subprocess.run([
            "git", "-c", "user.name=Neovim Fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "commit", "-qm", "Initial fixture",
        ], cwd=root, check=True)
        subprocess.run(["git", "branch", "fixture-review"], cwd=root, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--no-git", action="store_true")
    args = parser.parse_args()
    make_fixture(args.destination, git=not args.no_git)
