"""Local configuration loading and validation."""
from __future__ import annotations

import copy
import json
import re
from pathlib import Path

from ticket_pilot import paths, runs

DEFAULTS = {
    "max_commit_lines": 999,
    "poll_minutes": 5,
    "ready_statuses": ["To Start"],
    "generated_globs": [],
    "snapshot_globs": ["**/__Snapshots__/**"],
}

REVIEW_KINDS = ("gerrit", "github")
JIRA_LINE_CHOICES = ("ask", "always", "never")


REPO_STRING_KEYS = (
    "setup_command", "ci_review_prompt", "ci_review_command", "launch_skill", "sync_command", "editor",
)
TOP_STRING_KEYS = (
    "sync_command",
    "reviewer_agent",
    "auditor_agent",
    "terminal_app",
    "permission_mode",
    "git_client",
)


ENV_NAME_PATTERN = r"[A-Za-z_][A-Za-z0-9_]*"


def _env_problems(name: str, env) -> list[str]:
    if not isinstance(env, dict):
        return ["repos[%s].env must be an object of string to string" % name]
    problems = []
    for key, value in env.items():
        if not re.fullmatch(ENV_NAME_PATTERN, key):
            problems.append("repos[%s].env: invalid variable name %r" % (name, key))
        if not isinstance(value, str):
            problems.append("repos[%s].env.%s must be a string" % (name, key))
    return problems


def load(path: Path | None = None) -> dict:
    """Read the config file and apply defaults.

    A missing file does not raise: defaults are returned with `_missing=True`
    and `_path` set so that `validate` can report it.
    """
    config_file = Path(path) if path is not None else paths.config_path()
    cfg = copy.deepcopy(DEFAULTS)
    cfg["_path"] = str(config_file)
    if not config_file.is_file():
        cfg["_missing"] = True
        return cfg
    with config_file.open() as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        cfg["_invalid"] = "config must be a JSON object, got %s" % type(data).__name__
        return cfg
    cfg.update(data)
    return cfg


def _guidelines_problems(name: str, guidelines) -> list[str]:
    """`guidelines` is a list of existing paths (folders or files), `~` allowed."""
    if not isinstance(guidelines, list) or not all(isinstance(path, str) and path for path in guidelines):
        return ["repos[%s].guidelines must be a list of paths" % name]
    return [
        "repos[%s].guidelines does not exist: %s" % (name, path)
        for path in guidelines
        if not Path(path).expanduser().exists()
    ]


def validate(cfg: dict) -> list[str]:
    """Return human-readable problems (empty list means the config is OK)."""
    if cfg.get("_missing"):
        return ["config file not found: %s" % cfg.get("_path", "")]

    if cfg.get("_invalid"):
        return [cfg["_invalid"]]

    problems: list[str] = []
    repos = cfg.get("repos")
    if not isinstance(repos, list):
        problems.append("repos must be a list")
        repos = []
    seen = set()
    for index, repo in enumerate(repos):
        if not isinstance(repo, dict):
            problems.append("repos[%d] must be an object" % index)
            continue
        name = repo.get("name")
        if not isinstance(name, str) or not name:
            problems.append("repos[%d].name must be a non-empty string" % index)
            continue
        if not re.fullmatch(runs.REPO_PATTERN, name):
            problems.append("repos[%d].name must match ^%s$" % (index, runs.REPO_PATTERN))
            continue
        if name in seen:
            problems.append("repos[%s].name is duplicated" % name)
        seen.add(name)
        # Optional: the app leaves it out when it cannot tell how the repo is reviewed.
        if "review" in repo and repo.get("review") not in REVIEW_KINDS:
            problems.append("repos[%s].review must be 'gerrit' or 'github'" % name)
        if not repo.get("main_branch"):
            problems.append("repos[%s].main_branch is required" % name)
        repo_path = repo.get("path")
        if not repo_path:
            problems.append("repos[%s].path is required" % name)
        elif not isinstance(repo_path, str):
            problems.append("repos[%s].path must be a string" % name)
        elif not Path(repo_path).expanduser().is_dir():
            problems.append("repos[%s].path does not exist: %s" % (name, repo_path))
        for key in REPO_STRING_KEYS:
            if key in repo and not isinstance(repo[key], str):
                problems.append("repos[%s].%s must be a string" % (name, key))
        if "env" in repo:
            problems.extend(_env_problems(name, repo["env"]))
        if "guidelines" in repo:
            problems.extend(_guidelines_problems(name, repo["guidelines"]))
        prompt = repo.get("ci_review_prompt")
        if (
            isinstance(prompt, str)
            and prompt
            and isinstance(repo_path, str)
            and Path(repo_path).expanduser().is_dir()
            and not (Path(repo_path).expanduser() / prompt).is_file()
        ):
            problems.append(
                "repos[%s].ci_review_prompt does not exist: %s" % (name, prompt)
            )

    backend = cfg.get("backend")
    if backend is None:
        backend = {}
    if not isinstance(backend, dict):
        problems.append("backend must be an object")
        backend = {}
    for key in ("repos", "api_docs"):
        entries = backend.get(key, [])
        if not isinstance(entries, list):
            problems.append("backend.%s must be a list" % key)
            continue
        for entry in entries:
            if not isinstance(entry, str):
                problems.append("backend.%s entries must be strings" % key)
            elif not Path(entry).expanduser().exists():
                problems.append("backend.%s path does not exist: %s" % (key, entry))

    for key in TOP_STRING_KEYS:
        if key in cfg and not isinstance(cfg[key], str):
            problems.append("%s must be a string" % key)

    if "stuck_minutes" in cfg:
        stuck = cfg["stuck_minutes"]
        if not isinstance(stuck, dict):
            problems.append("stuck_minutes must be an object of step name to minutes")
        else:
            for step_name, minutes in stuck.items():
                if step_name not in runs.STEP_NAMES:
                    problems.append("stuck_minutes: unknown step %r" % step_name)
                elif isinstance(minutes, bool) or not isinstance(minutes, int) or minutes <= 0:
                    problems.append("stuck_minutes.%s must be a positive integer" % step_name)

    # Workflow settings, edited from the app: absent means the default ("ask", true, true).
    if "jira_line" in cfg and cfg["jira_line"] not in JIRA_LINE_CHOICES:
        problems.append("jira_line must be one of %s" % ", ".join('"%s"' % c for c in JIRA_LINE_CHOICES))
    for key in ("compare_platforms", "test_in_app"):
        if key in cfg and not isinstance(cfg[key], bool):
            problems.append("%s must be true or false" % key)

    lines = cfg.get("max_commit_lines")
    if isinstance(lines, bool) or not isinstance(lines, int) or lines <= 0:
        problems.append("max_commit_lines must be a positive integer")
    return problems


def repo_by_name(cfg: dict, name: str) -> dict | None:
    repos = cfg.get("repos")
    if not isinstance(repos, list):
        return None
    for repo in repos:
        if isinstance(repo, dict) and repo.get("name") == name:
            return repo
    return None


# Settings the skill may save once a run worked them out (`tp config-set`): a string replaces the value,
# a list gains it once.
SETTABLE_REPO_KEYS = {
    "setup_command": str,
    "sync_command": str,
    "launch_skill": str,
    "ci_review_prompt": str,
    "ci_review_command": str,
    "guidelines": list,
}
SETTABLE_TOP_KEYS = {
    "sync_command": str,
    "backend.repos": list,
    "backend.api_docs": list,
}


def set_value(key: str, value: str, repo_name: str | None = None, path: Path | None = None) -> list[str]:
    """Save one setting in the config file, every other key kept; return the problems (nothing written).

    The file is written only when the result passes `validate`; a symlinked config is edited where it
    points.
    """
    allowed = SETTABLE_REPO_KEYS if repo_name else SETTABLE_TOP_KEYS
    if key not in allowed:
        where = "a repo" if repo_name else "the top level"
        return ["%s cannot be set on %s; settable: %s" % (key, where, ", ".join(sorted(allowed)))]
    config_file = (Path(path) if path is not None else paths.config_path()).resolve()
    try:
        data = json.loads(config_file.read_text())
    except (OSError, ValueError) as error:
        return ["config file is not readable JSON: %s" % error]
    if not isinstance(data, dict):
        return ["config must be a JSON object"]
    if repo_name:
        target = repo_by_name(data, repo_name)
        if target is None:
            return ["no repo named %s in the config" % repo_name]
    else:
        target = data
    *parents, leaf = key.split(".")
    for parent in parents:
        target = target.setdefault(parent, {})
        if not isinstance(target, dict):
            return ["%s is not an object" % parent]
    if allowed[key] is list:
        values = target.get(leaf) if isinstance(target.get(leaf), list) else []
        if value not in values:
            values.append(value)
        target[leaf] = values
    else:
        target[leaf] = value
    checked = copy.deepcopy(DEFAULTS)
    checked.update(copy.deepcopy(data))
    checked["_path"] = str(config_file)
    problems = validate(checked)
    if problems:
        return problems
    temporary = config_file.with_name(config_file.name + ".tmp")
    temporary.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    temporary.replace(config_file)
    return []
