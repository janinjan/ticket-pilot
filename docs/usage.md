# Using ticket-pilot

In Claude Code, from one of your configured repositories: `/ticket-pilot:start <KEY>`.

The skill reads the ticket, shows the numbered requests and asks for your go. The go asks only what your settings leave to ask (the `JIRA: <KEY>` line when `jira_line` is `ask`), and one line says what the run applies: the JIRA line, the comparison with the other platforms, and the test in the app (driven by the skill when it can, with mobile-mcp connected or `adb` on Android, else with the cases for you to run). An answer at the go changes a setting for that run only. The test in the app comes after the commits: the run asks once whether to run it now, and waits for your answer ("Answer" on the card); on a no, or with "Skip the test" in your go, or with `test_in_app` off, the test is left to you: the report then holds the test plan with every result ❓, and you can still ask for the test later. A case that fails is fixed as a fixup into its commit, after the skill checked that the branch was not sent yet (it asks first when it was), then the report is written. For a ticket already merged, say "test only" at the go, or accept when the skill finds it merged: it then checks the current main branch in the app instead of coding, in a worktree detached at `origin/<main_branch>`, with no branch and no commit, and the report holds the test plan with its results and screenshots (a failing case is reported as a regression, to fix in a normal run). It looks for answers itself before asking (in the app it drives, the repo, the config and the tools, retrying tooling failures), so questions are rare: they come one at a time, each with a recommendation. At the end you get a report and the command to send the branch; running it is up to you. The report is also saved next to the run state (`runs/<KEY>--<repo>.report.md`), with the screenshots of the test in the app in `runs/<KEY>--<repo>.screenshots/`, each cited next to its result. A run tested in the app also gets its report as a web page (`runs/<KEY>--<repo>.report.html`), every screenshot shown under the case it proves, the ones the report does not cite at the end; "Read the report" opens it in your browser. "Remove worktree…" deletes them all. The test runs on a device of its own: on iOS a simulator named `ticket-pilot`, created once and reused, never one of yours.

Useful `tp` commands (`TP_ROOT` is defined in [Configuration](configuration.md#the-installed-plugin); with the alias, just `tp ...`):

```sh
"$TP_ROOT/bin/tp" run-list                 # every run: id, status, step, worktree
"$TP_ROOT/bin/tp" run-show <KEY>--<repo>   # state of a run
"$TP_ROOT/bin/tp" run-shell <KEY>--<repo> '<cmd>'  # one command in the run's worktree, with its env, in your login shell
"$TP_ROOT/bin/tp" commit-size --staged     # size of the staged change against the threshold
"$TP_ROOT/bin/tp" config-set --repo <repo> setup_command '<cmd>'  # save one setting, every other key kept
"$TP_ROOT/bin/tp" run-shots <KEY>--<repo>  # the folder of the screenshots of the test in the app
```

`config-set` sets, on a repo entry (`--repo`), `setup_command`, `sync_command`, `launch_skill`, `ci_review_prompt`, `ci_review_command` or adds a `guidelines` entry; without `--repo`, `sync_command` or adds a `backend.repos` or `backend.api_docs` entry. It writes nothing, and says why, when the key is not one of these, the repo is unknown or the result would not pass `config-check`; a symlinked config is edited where it points.

If a run was stopped, starting the same ticket again offers to resume it at the step where it stopped.
