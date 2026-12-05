# Configuration

## The installed plugin

After `claude plugin install`, the plugin lives in Claude Code's cache, not in a checkout you control:

```
~/.claude/plugins/cache/ticket-pilot/ticket-pilot/<version>/
```

Find the latest one and keep it in a variable (in a local-development setup, use your checkout instead, for example `TP_ROOT=/path/to/ticket-pilot`, the same path as `--plugin-dir`):

```sh
TP_ROOT=$(ls -d ~/.claude/plugins/cache/ticket-pilot/ticket-pilot/*/ | sort -V | tail -1)
```

Optionally, add a shell alias so that `tp` works from anywhere (put it in your shell profile with the `TP_ROOT` line):

```sh
alias tp="$TP_ROOT/bin/tp"
```

The path changes with each plugin version, so run the `TP_ROOT` line again after an update.

The menu bar app writes the config itself ("Connect Jira →", then "Add your repositories →", and Settings › Repositories): edit the file only for the advanced keys of the [reference](#reference). Without the app: The skill fills in the rest as it works: when a run works out a setting the repo entry lacks (`setup_command`, `launch_skill`, `guidelines`, the backend checkout or API docs), it asks once, after the commits and before the test in the app, whether to save it (`launch_skill`, learned by the test in the app, at the end of that test) for the next tickets, and saves it with `tp config-set` only on a yes; `ci_review_command` is offered when the CI review job is found, in step 8.

1. Copy the example config:

   ```sh
   mkdir -p ~/.config/ticket-pilot
   cp "$TP_ROOT/config.example.json" ~/.config/ticket-pilot/config.json
   ```

   Set `TICKET_PILOT_CONFIG` to use another location, and `TICKET_PILOT_HOME` to move the state directory.

2. Edit it: your Jira site, one entry per repository, and the backend paths.
3. Jira access: the menu bar app reads Jira through the Atlassian sign-in ("Connect Jira →") and the skill through the Atlassian MCP server of Claude Code. There is no API token.
4. Validate it:

   ```sh
   "$TP_ROOT/bin/tp" config-check
   ```

   It prints `OK`, or one line per problem (exit code 2).

## Reference

Paths accept `~`. Keys marked optional can be omitted.

| Key | Required | Meaning | Default |
|---|---|---|---|
| `jira.site` | yes | Base URL of your Jira site | none |
| `repos` | yes | List of repositories the plugin may work in | none |
| `repos[].name` | yes | Unique short name, used in run ids (`KEY--name`) | none |
| `repos[].path` | yes | Main checkout of the repository (must exist) | none |
| `repos[].main_branch` | yes | Branch worktrees are created from (`origin/<main_branch>`) | none |
| `repos[].review` | no | `gerrit` or `github`: decides the command printed to send the branch; left out, the report gives the branch with no command to send it (the app leaves it out when it cannot tell) | none |
| `repos[].match` | no | `title_prefixes`, `labels`, `components`: how twin tickets of this platform are recognised | none |
| `repos[].setup_command` | no | Command run in a new worktree and after each checkout of step 8 (project generation, generated code, dependencies) | repo's own build skill |
| `repos[].env` | no | Object of environment variables applied to every command the skill runs in the worktree (build, tests, `setup_command`, `ci_review_command`), through `tp run-shell` (`tp run-env` prints them as export lines). Names match `[A-Za-z_][A-Za-z0-9_]*`, values are strings that may use `{worktree}` and `{repo}` (absolute paths of the run's worktree and of the main checkout) | none |
| `repos[].sync_command` | no | Overrides the top-level `sync_command` for this repo | top-level, else `git fetch origin` |
| `repos[].launch_skill` | no | Skill used to build and launch the app in step 9 (for example a repo's `bazel` skill). Without one, the skill uses the platform's own commands: on Android an emulator of `emulator -list-avds`, the Gradle install task and `adb`, which also drives the app (screenshots, taps); on iOS the repo's build and `xcrun simctl install` and `launch`, the app being driven only by a device MCP server such as mobile-mcp, else the cases are handed to you | repo's own launch skill, else the platform's commands |
| `repos[].ci_review_prompt` | no | Path relative to the repo of the prompt your CI review bot uses; passed to the reviewer (must exist) | none |
| `repos[].ci_review_command` | no | Command, run from the worktree, that replays your CI review bot locally on one commit (same context, prompt, output schema and call as the CI job) and prints its comments without posting them. Receives `TP_REV` (commit), `TP_BASE` (base commit) and `TP_WORKTREE`. Run once per commit in step 8: it may cost what one CI review costs | none: only the reviewer runs, and the report says the CI chain was not replayed |
| `repos[].guidelines` | no | Folders or files of team conventions kept outside the repository (for example a team handbook checkout, `["~/src/team-guidelines/docs"]`): read in step 3 for the architecture, followed in step 5, and given to the reviewer and the auditor in step 8 (each must exist) | none: only the repo's own instructions |
| `repos[].editor` | no | Application the menu bar app opens a run's worktree in ("Open in <editor>", in a card's ⋯ menu): an app name, or an absolute `.app` path to force one copy. With several copies of an app (`Xcode_27.app` and `Xcode_27.1.app`, `Android Studio Preview.app`), the one with the highest version is opened | by project type, among the installed apps: Xcode for an `.xcworkspace`, `.xcodeproj` or `Package.swift`; Android Studio for a Gradle project; else the first of Visual Studio Code, Cursor and WebStorm for a `package.json` |
| `backend.repos` | no | Backend checkouts read in step 3 | `[]` |
| `backend.api_docs` | no | API documentation paths read in step 3 | `[]` |
| `sync_command` | no | Command that syncs a repo before a worktree is created | `git fetch origin` |
| `reviewer_agent` | no | Agent type used as reviewer | `ticket-pilot:reviewer` |
| `auditor_agent` | no | Agent type used as auditor | `ticket-pilot:auditor` |
| `terminal_app` | no | Terminal application used by the menu bar app to open sessions | else the known terminal (Ghostty, Orca, iTerm, Warp, WezTerm, kitty) hosting a running `claude`, else the only one of them installed, else the app macOS opens `.command` files with, else Terminal |
| `permission_mode` | no | Claude Code permission mode used by the menu bar app to start sessions | none |
| `git_client` | no | Git client the menu bar app opens a finished run's worktree in ("Review in <git client>") | the first installed of GitHub Desktop, Fork, Tower, Sourcetree and GitKraken |
| `jira_line` | no | Whether the commits get a `JIRA: <KEY>` line: `ask` (the go asks), `always` or `never` (the go only reminds it). Set from the app's Settings | `ask` |
| `compare_platforms` | no | Whether the research looks for the twin tickets and the code of the other platforms (`false`: only the ticket, the backend, precedents, architecture and local work of the ticket's repo). Read at the go of each run; set in the app's steps window | `true` |
| `test_in_app` | no | Whether the run asks, once the commits are ready, to test in the app before the report (`false`: no question, the report holds the test plan left not run, and you can still ask for the test later). Read at the go of each run; set in the app's steps window | `true` |
| `max_commit_lines` | no | Review size threshold: added plus removed lines per commit | `999` |
| `generated_globs` | no | Files excluded from the commit size count | `[]` |
| `snapshot_globs` | no | Snapshot files excluded from the commit size count | `["**/__Snapshots__/**"]` |
| `poll_minutes` | no | Polling interval in minutes, for the menu bar app | `5` |
| `stuck_minutes` | no | Minutes after which a running step shows "Maybe stuck" in the menu bar app, by step name (`implement`, `verify`, ...) | built-in per-step thresholds |
| `ready_statuses` | no | Jira statuses meaning a ticket is ready to start, for the menu bar app | `["To Start"]` |
| `finished_statuses` | no | Jira statuses of the "in progress" category that mean the work is finished, left out of the menu bar app's In progress list | `["To Deliver"]` |
