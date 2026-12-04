"""Persistent state of ticket runs, one JSON file per run."""
from __future__ import annotations

import json
import os
import re
import tempfile
from datetime import datetime, timezone

from ticket_pilot import paths, report_page

STEP_NAMES = [
    "understand",
    "prepare",
    "research",
    "compare",
    "implement",
    "verify",
    "review",
    "commits",
    "app_test",
    "report",
]

WAIT_KINDS = ("go", "question", "launch_app", "report")
# Set only by the Stop hook: the turn ended with no recorded question.
INPUT_KIND = "input"

KEY_PATTERN = r"[A-Z][A-Z0-9]+-\d+"
REPO_PATTERN = r"[A-Za-z0-9._-]+"
LANGUAGE_PATTERN = r"[a-z]{2,3}(-[A-Z]{2})?"


def now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


_now = now


def validate(key: str, repo: str) -> None:
    """Raise ValueError unless key and repo are safe to name a run file."""
    if not isinstance(key, str) or not re.fullmatch(KEY_PATTERN, key):
        raise ValueError("invalid ticket key: %r (expected %s)" % (key, KEY_PATTERN))
    if not isinstance(repo, str) or not re.fullmatch(REPO_PATTERN, repo):
        raise ValueError("invalid repo name: %r (expected %s)" % (repo, REPO_PATTERN))


def run_id(key: str, repo: str) -> str:
    validate(key, repo)
    return "%s--%s" % (key, repo)


def _path(run_identifier: str):
    return paths.runs_dir() / ("%s.json" % run_identifier)


def load(run_identifier: str) -> dict | None:
    try:
        with open(_path(run_identifier), encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def save(run: dict) -> None:
    run["updated_at"] = _now()
    directory = paths.runs_dir()
    descriptor, temp_name = tempfile.mkstemp(dir=str(directory), suffix=".tmp")
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(run, handle, indent=2)
        os.replace(temp_name, str(_path(run["id"])))
    except BaseException:
        if os.path.exists(temp_name):
            os.unlink(temp_name)
        raise


def _require(run_identifier: str) -> dict:
    run = load(run_identifier)
    if run is None:
        raise KeyError(run_identifier)
    return run


def start(key: str, repo: str, repo_path: str) -> dict:
    identifier = run_id(key, repo)
    existing = load(identifier)
    if existing is not None:
        return existing
    now = _now()
    run = {
        "id": identifier,
        "key": key,
        "title": None,
        "repo": repo,
        "repo_path": repo_path,
        "worktree": None,
        "branch": None,
        "session_id": None,
        "session": None,
        "step": 1,
        "step_name": STEP_NAMES[0],
        # The order of STEP_NAMES this run was started with; an older run, without it, had the test in
        # the app at step 7, before the review.
        "steps_order": 2,
        "status": "running",
        "waiting": None,
        "language": None,
        "jira_line": None,
        # Whether step 9 tests in the app (true) or leaves it to the user (false); set at the go.
        "app_test": None,
        # Whether step 3 looks at the other platforms (true) or only at the ticket's repo; set at the go.
        "compare_platforms": None,
        # True for a run that only tests in the app what is already merged: no branch, no commit.
        "test_only": False,
        "requests": [],
        "history": [{"step": 1, "started_at": now}],
        "created_at": now,
        "updated_at": now,
    }
    save(run)
    return run


def set_step(run_identifier: str, step: int, name: str) -> dict:
    run = _require(run_identifier)
    now = _now()
    last = run["history"][-1] if run["history"] else None
    still_open = last is not None and "ended_at" not in last
    if not (still_open and run["step"] == step and last["step"] == step):
        if still_open:
            last["ended_at"] = now
        run["history"].append({"step": step, "started_at": now})
    run["step"] = step
    run["step_name"] = name
    run["status"] = "running"
    run["waiting"] = None
    save(run)
    return run


def set_waiting(run_identifier: str, kind: str, text: str) -> dict:
    if kind not in WAIT_KINDS:
        raise ValueError("kind must be one of: %s" % ", ".join(WAIT_KINDS))
    run = _require(run_identifier)
    run["status"] = "waiting"
    run["waiting"] = {"kind": kind, "text": text, "since": _now()}
    save(run)
    return run


def set_done(run_identifier: str) -> dict:
    run = _require(run_identifier)
    run["status"] = "done"
    run["waiting"] = {"kind": "report", "text": "", "since": _now()}
    save(run)
    return run


def report_path(run_identifier: str):
    """Where the final report of a run is kept, next to its state, for the menu bar app to open."""
    return paths.runs_dir() / ("%s.report.md" % run_identifier)


def screenshots_dir(run_identifier: str):
    """Where step 9 keeps the screenshots of a run, next to its report; made on demand, readable by the
    user only. Releasing the run deletes it with the report."""
    _require(run_identifier)
    folder = paths.runs_dir() / ("%s.screenshots" % run_identifier)
    folder.mkdir(mode=0o700, exist_ok=True)
    os.chmod(folder, 0o700)
    return folder


def report_page_path(run_identifier: str):
    """Where the report of a run tested in the app is kept as a web page, with its screenshots."""
    return paths.runs_dir() / ("%s.report.html" % run_identifier)


def _write_private(target, text: str) -> None:
    descriptor, temp_name = tempfile.mkstemp(dir=str(target.parent), suffix=".tmp")
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(temp_name, str(target))
    except BaseException:
        if os.path.exists(temp_name):
            os.unlink(temp_name)
        raise


def save_report(run_identifier: str, text: str):
    """Replaces the run's report with `text` (Markdown), readable by the user only. When the run kept
    screenshots, the report is also written as a web page that shows them; returns its path, else None
    (and a page left by an earlier report is removed)."""
    run = _require(run_identifier)
    if not text.strip():
        raise ValueError("the report is empty")
    _write_private(report_path(run_identifier), text if text.endswith("\n") else text + "\n")
    folder = paths.runs_dir() / ("%s.screenshots" % run_identifier)
    shots = sorted(
        entry.name for entry in folder.iterdir()
        if entry.is_file() and report_page.SHOT_PATTERN.fullmatch(entry.name)
    ) if folder.is_dir() else []
    page = report_page_path(run_identifier)
    if not shots:
        if page.exists():
            page.unlink()
        return None
    title = run["key"] + (" — %s" % run["title"] if run.get("title") else "")
    subtitle = " · ".join(part for part in (run.get("repo"), run.get("branch"), _now()[:10]) if part)
    _write_private(page, report_page.render(
        text, title=title, subtitle=subtitle, shots_folder=folder.name, shots=shots, language=run.get("language"),
    ))
    return page


def update(run_identifier: str, **fields) -> dict:
    run = _require(run_identifier)
    run.update(fields)
    save(run)
    return run


def existing_runs() -> list:
    """All stored runs, without creating the state directory."""
    directory = paths.state_home() / "runs"
    if not directory.is_dir():
        return []
    loaded = (load(path.stem) for path in sorted(directory.glob("*.json")))
    return [run for run in loaded if run is not None]


def find_by_session(session_id: str) -> dict | None:
    for run in existing_runs():
        if run.get("session_id") == session_id:
            return run
    return None


def bind_session(run_identifier: str, session_id: str) -> dict:
    return update(run_identifier, session_id=session_id)
