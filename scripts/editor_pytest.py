"""Pytest plugin for the editor's test tree.

Loaded with `-p editor_pytest`. It lists collected tests in the file named by
NVIM_PYTEST_COLLECT and writes outcomes to the file named by NVIM_PYTEST_RESULTS.
"""

import json
import os
import re

_outcomes = {}
_errors = []


def _absolute(config, nodeid):
    path, separator, name = nodeid.partition("::")
    return os.path.realpath(os.path.join(str(config.rootdir), path)) + separator + name


def _write(config, variable, value):
    target = os.environ.get(variable)
    # Workers started by pytest-xdist inherit the variables; only the controller reports.
    if target and not hasattr(config, "workerinput"):
        with open(target, "w", encoding="utf-8") as stream:
            json.dump(value, stream)


def pytest_collectreport(report):
    if report.failed:
        lines = str(report.longrepr).strip().splitlines()
        _errors.append({"nodeid": report.nodeid, "message": re.sub(r"^E\s+", "", lines[-1]) if lines else "Collection failed"})


def pytest_collection_finish(session):
    tests = [{"id": _absolute(session.config, item.nodeid), "line": (item.location[1] or 0) + 1} for item in session.items]
    errors = [{"id": _absolute(session.config, error["nodeid"]), "message": error["message"]} for error in _errors]
    _write(session.config, "NVIM_PYTEST_COLLECT", {"tests": tests, "errors": errors})


def pytest_runtest_logreport(report):
    # Setup and teardown report separately: any failure wins, and a call result beats their passes.
    if report.failed:
        _outcomes[report.nodeid] = "failed"
    elif report.skipped:
        _outcomes.setdefault(report.nodeid, "skipped")
    elif report.when == "call":
        _outcomes.setdefault(report.nodeid, "passed")


def pytest_sessionfinish(session):
    _write(session.config, "NVIM_PYTEST_RESULTS", {_absolute(session.config, key): value for key, value in _outcomes.items()})
