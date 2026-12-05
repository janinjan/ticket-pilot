# ticket-pilot

A Claude Code plugin that turns an assigned Jira ticket into verified, review-ready commits.

You give it a ticket key. It reads everything linked to the ticket, waits for your go, then works in a dedicated git worktree and stops at local commits, a test plan and a report. It never sends anything to anyone on its own.

<img src="docs/screenshots/steps-dark.png" alt="The TicketPilot panel with a ticket waiting for the go, a run at step 5 of 10 and its steps, next to tickets ready to start" width="690">

## Quick start

1. Install the menu bar app: download `TicketPilot-<version>.zip` from the [latest release](https://github.com/janinjan/ticket-pilot/releases/latest), unzip it and move `TicketPilot.app` to `/Applications`, then open it. It offers to install the Claude Code plugin it carries. Without the app, install the plugin alone:

   ```sh
   claude plugin marketplace add janinjan/ticket-pilot
   claude plugin install ticket-pilot@ticket-pilot
   ```

2. In the app, choose "Connect Jira →" and sign in to Atlassian: the app writes your Jira site and email in its config. Then choose "Add your repositories →": the app lists the checkouts of `~/Developer` (or a folder you pick) with what it detects (platform, main branch, review kind); tick yours and choose Add. No file to edit; the config file is only for the advanced options (see [Configure](#configure)).
3. In Claude Code, from one of your configured repositories: `/ticket-pilot:start <KEY>`.

## What it does

Running `/ticket-pilot:start <KEY>` walks through 10 steps. Two parts can be turned off in the app's steps window: the comparison with the other platforms (step 3) and the test in the app (step 9).

1. Understand: read the ticket, every comment and every linked source, then list the numbered requests and wait for your go.
2. Prepare: sync the repo, create a dedicated worktree and branch, and run the repo setup.
3. Research: explore in parallel the backend contract, precedents and the module architecture, and the twin tickets and the code of the other platforms unless `compare_platforms` is `false`.
4. Compare and decide: build a comparison table, ask one question per real divergence, and settle the target behaviour.
5. Implement: write the change behind a feature toggle, with tests, following the repo conventions.
6. Verify: build, run the tests, check snapshots, test necessity, and that the toggle OFF behaviour is unchanged.
7. Review and audit: run a reviewer agent (score from -2 to +2) and an auditor agent with a fresh context, then fix what is confirmed.
8. Commits: create Conventional Commits, split by size when over the threshold, and verify every commit one by one.
9. Test in the app: ask whether to test now, then launch the app and drive it, and run the QA-format test plan; with `test_in_app` set to `false`, no question: the report holds the test plan for you to run.
10. Report: summarize requests, alignment, proofs and the test plan with its results, and print the command that sends the branch.

Progress is tracked per run in the ticket-pilot state directory, so a stopped run can be resumed.

The plugin also ships:

- a read-only `reviewer` agent and a read-only `auditor` agent;
- hooks that record which Claude Code session belongs to which run, and when it ends; on each prompt of a run that is not done, they remind Claude to look for answers itself before asking and, when the run has a recorded language, to keep writing in that language;
- the `tp` command line tool.

## Install

Requirements:

- macOS 14 or later
- `/usr/bin/python3` (installed with the Command Line Tools: `xcode-select --install`); only the standard library is used
- git
- The Atlassian MCP server and the one of your design tool (Figma, Miro…) are recommended for step 1 (reading tickets, Confluence pages and designs). Without them the skill lists those sources as unread.

### The menu bar app

The simplest path: download `TicketPilot-<version>.zip` from the [releases](https://github.com/janinjan/ticket-pilot/releases), unzip it and move `TicketPilot.app` to `/Applications`. The app is signed with a Developer ID and notarized by Apple, so it opens without a Gatekeeper warning. When the plugin is missing, or older than the copy in the app, the panel offers to install or update it (see [Menu bar app](#menu-bar-app)).

To build it from a checkout instead (needs Xcode, for `swift`):

```sh
./install.sh --from-source
```

The script builds the app with `build-app.sh` (a universal binary, with the version of `.claude-plugin/plugin.json` and a copy of the plugin in `Contents/Resources/plugin`: its manifests, skills, agents, hooks, `bin/`, `ticket_pilot/`, the license, this README and `config.example.json`, never `app/` or `tests/`), signs it, quits a running copy, installs it as `/Applications/TicketPilot.app` and opens it.

- It signs with `TICKET_PILOT_SIGN_IDENTITY` when set (one of your code signing identities, see `security find-identity -v -p codesigning`), else ad hoc. Signed ad hoc, the app is a new app for the Keychain after each reinstall, so macOS asks again to allow it to read the Jira sign-in; with an identity, it stays the same app and "Always Allow" lasts.
- Besides the build folder `app/.build`, it writes only `/Applications/TicketPilot.app` (it needs `/Applications` to be writable by you; otherwise it stops and tells you) and removes an old `~/Applications/TicketPilot.app`. It never uses `sudo`.
- `swift build` may warn that x86_64 is deprecated for the newest macOS target; the warning is harmless.

Signing with a Developer ID and notarizing a build to share it, by hand or on GitHub on each version tag: see [docs/RELEASING.md](docs/RELEASING.md).

### The plugin alone

From the marketplace of this repository:

```sh
claude plugin marketplace add janinjan/ticket-pilot
claude plugin install ticket-pilot@ticket-pilot
```

For local development, point Claude Code at a checkout:

```sh
claude --plugin-dir /path/to/ticket-pilot
```

## Configure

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

The menu bar app writes the config itself ("Connect Jira →", then "Add your repositories →", and Settings › Repositories): edit the file only for the advanced keys of the [reference](#configuration-reference). Without the app: The skill fills in the rest as it works: when a run works out a setting the repo entry lacks (`setup_command`, `launch_skill`, `guidelines`, the backend checkout or API docs), it asks once, after the commits and before the test in the app, whether to save it (`launch_skill`, learned by the test in the app, at the end of that test) for the next tickets, and saves it with `tp config-set` only on a yes; `ci_review_command` is offered when the CI review job is found, in step 8.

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

## Configuration reference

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

## Usage

From inside one of the configured repositories, in Claude Code:

```
/ticket-pilot:start <KEY>
```

The skill reads the ticket, shows the numbered requests and asks for your go. The go asks only what your settings leave to ask (the `JIRA: <KEY>` line when `jira_line` is `ask`), and one line says what the run applies: the JIRA line, the comparison with the other platforms, and the test in the app (driven by the skill when it can, with mobile-mcp connected or `adb` on Android, else with the cases for you to run). An answer at the go changes a setting for that run only. The test in the app comes after the commits: the run asks once whether to run it now, and waits for your answer ("Answer" on the card); on a no, or with "Skip the test" in your go, or with `test_in_app` off, the test is left to you: the report then holds the test plan with every result ❓, and you can still ask for the test later. A case that fails is fixed as a fixup into its commit, after the skill checked that the branch was not sent yet (it asks first when it was), then the report is written. For a ticket already merged, say "test only" at the go, or accept when the skill finds it merged: it then checks the current main branch in the app instead of coding, in a worktree detached at `origin/<main_branch>`, with no branch and no commit, and the report holds the test plan with its results and screenshots (a failing case is reported as a regression, to fix in a normal run). It looks for answers itself before asking (in the app it drives, the repo, the config and the tools, retrying tooling failures), so questions are rare: they come one at a time, each with a recommendation. At the end you get a report and the command to send the branch; running it is up to you. The report is also saved next to the run state (`runs/<KEY>--<repo>.report.md`), with the screenshots of the test in the app in `runs/<KEY>--<repo>.screenshots/`, each cited next to its result. A run tested in the app also gets its report as a web page (`runs/<KEY>--<repo>.report.html`), every screenshot shown under the case it proves, the ones the report does not cite at the end; "Read the report" opens it in your browser. "Remove worktree…" deletes them all. The test runs on a device of its own: on iOS a simulator named `ticket-pilot`, created once and reused, never one of yours.

Useful `tp` commands (`TP_ROOT` is defined in Configure; with the alias, just `tp ...`):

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

## Menu bar app

A small macOS app (`app/`, Swift, macOS 14 or later) that lives in the menu bar, installed as `/Applications/TicketPilot.app` (see [Install](#install)). It polls Jira for your assigned tickets, lists the runs and the questions waiting for you, and notifies you when something needs you:

- a go, a question or "launch the app" is notified at once, with sound, and so is a ready report;
- a plain end of a Claude Code turn only when it is still unanswered two minutes later, silently;
- with Ghostty, nothing is notified while Ghostty is in front on the run's tab (its title names the ticket); the panel and the badge still show the wait.

### The plugin it carries

When the plugin is missing, or older than the copy in the app, the panel shows "Install the Claude Code plugin…" or "Update the Claude Code plugin (<installed> → <carried>)…" (Settings › Diagnostics has the same as "Install…" or "Update…"). The app first reads `claude plugin marketplace list`, then shows the exact commands it will run and waits for Install (Update when the plugin is already installed):

- if a marketplace named `ticket-pilot` is already configured (for example from GitHub), it stays the source: `claude plugin marketplace update ticket-pilot`, then `claude plugin update ticket-pilot@ticket-pilot` (or `claude plugin install ticket-pilot@ticket-pilot` when the plugin is not installed);
- otherwise the copy inside the app becomes the marketplace: `claude plugin marketplace add /Applications/TicketPilot.app/Contents/Resources/plugin`, then `claude plugin install ticket-pilot@ticket-pilot`.

A failed command is shown with its error output; after a success, restart your Claude Code sessions to use the plugin. A plugin newer than the app's copy (a newer release, a local checkout) is left alone.

### The panel

The menu bar shows the app's mark (three stacked chevrons) and, next to it, only what is worth a look: the number of runs that need you, else a "✓" when a report is ready and not opened yet, else nothing (a run in progress adds nothing). A small "!" means a setup problem: the panel says which. A dot means a ticket newly assigned to you waits under "New" in the panel. The number of tickets to do is not shown there; it lives in the panel.

A click on it opens a panel, from top to bottom. Its list of runs and tickets takes up to most of the screen's height, then scrolls; while some of it is below the bottom, a "More below" button scrolls to the end:

- a header with the app icon and a gear menu: About TicketPilot, Settings… and Send feedback (opens the project's issues page);
- a footer with Quit (⌘Q), always in sight, and, once Jira can be read (an Atlassian sign-in and a config that loads), a refresh button (⌘R) that reads your tickets at once, next to "Tickets updated <n> min ago";
- only when you must act, one line or a banner (otherwise the cards start right under the header): "N tickets need you" when runs wait for you (their cards are listed below), or, when the setup must be fixed, a banner, "Almost there! 👋" with what is missing ("Connect Jira to see your tickets here.") and the button that fixes it, with an arrow ("Connect Jira →"). The buttons, in this order of priority:
  - "Install Claude Code…" (opens its documentation);
  - "Install the Claude Code plugin…" (installs the plugin the app carries: "Install the TicketPilot plugin?" says what it is for and its version; then "TicketPilot plugin <version> installed" says that tickets started from TicketPilot use it, and that a Claude Code session already open sees it after a restart, since Claude Code loads plugins when a session starts. The commands it runs, `claude plugin marketplace add <the app's plugin folder>` and `claude plugin install ticket-pilot@ticket-pilot`, only show when one fails);
  - "Connect Jira…" when there is no config yet: the Atlassian sign-in (straight away when one is stored), then the app writes `jira.site` to `~/.config/ticket-pilot/config.json` (or `TICKET_PILOT_CONFIG`), creating it, and fills only what is missing in a file written by hand; with several Jira sites it asks which one, and an account with no Jira site gets "See why…" instead;
  - "Fix the config…" (a config that does not load: says why). Without a config, or with a broken one, the app does not read Jira and reads the config again each time the panel opens;
  - "Connect Jira…" (opens the Atlassian sign-in; also when the Keychain refuses to give the stored one);
  - "See why Jira refused…" (Atlassian's own message, an administrator block for example);
  - "Check again" (Jira unreachable);
  - "Add your repositories…" (no repository in the config): a window lists the main checkouts right inside the folder that holds the repos already added, else `~/Developer`, else a folder you pick ("Other folder…" picks another; a folder that is itself a checkout lists it alone; hidden folders, linked worktrees and repos already added are left out). Each row is a tick, the folder and what the app detected: the platform (iOS for an Xcode project or `Package.swift`, Android for Gradle, Web for a `package.json`), the main branch (`origin/HEAD`, else `main` or `master`) and the review kind (Gerrit for port 29418, its `/a/` HTTP path or a `gerrit…` or `review.…` host, GitHub for a `github` or `*.ghe.com` host; left out when none fits, as for a repo with no remote). A field only appears for a main branch that could not be found, and "Add N" waits for it. A platform found in one checkout only, and that the config does not have yet, is ticked; adding more repos later ticks nothing for a platform already there. The names are chosen: `ios`, `android` or `web` for the first ticked checkout of each platform, the folder's name for the others (numbered when taken), with the `match` rules of the platform, whatever the name (`[iOS]` and `iOS` for iOS, `[Android]`, `[AND]` and `Android` for Android, `[Web]` and `Web` for web; else `[<name>]` and `<name>`), so that a second checkout of a platform recognises its tickets too. A repo is written as its main checkout's root, the folder the skill finds it by.
  - "Repository not found: <name>…";
  - last, "Update the Claude Code plugin (<installed> → <carried>)…", since an older plugin still runs.

  The MCP servers and the disk space are only warnings and never show there;
- **New**: above the runs, the tickets newly assigned to you that the panel has not shown yet (a ticket's first assignment only; none at the first Jira read after install), until the panel closes after showing them, or the app quits with it open; opening the panel reads Jira again when the list is more than a minute old;
- **Waiting for you**: a card per run waiting for you: the ticket's title, a small line "KEY · iOS · <Jira status>" (the ticket's status in Jira, left out while unknown; never the run's own state, which is in the line below), then "Waiting for your answer: <question>" or "Waiting for your go." / "Waiting for your input.";
- **TicketPilot is working on**: a card per run at work, with its step and its duration ("Step 6 of 10 · Verifying (build, tests) · 12 min"), ten dots for the ten steps (filled up to the current one; each dot's tooltip names its step; a click shows, in a bubble attached to them, what each step does, which are done and which are off in your settings; a run waiting for you shows them too), and a "Maybe stuck" tag when a step runs much longer than usual;
- **Ready for you**: a card per finished run, "3 commits ready for review" (the commits checked out in its worktree that `origin/<main_branch>` does not have yet, compared by content, so a commit merged under another hash, as Gerrit does, is no longer counted; counted again each time the panel opens if `origin/<main_branch>` moved, after a fetch of yours: the app never fetches; "Ready for review" while unknown; "Report ready · no code change" for a run stopped before its worktree, a ticket already done for example, and "Test report ready · no code change", with no "Review in", for a run that only tested in the app), with no time (it no longer matters), "Review in <git client>" (opens the worktree in `git_client`, else the first installed of GitHub Desktop, Fork, Tower, Sourcetree and GitKraken; GitHub Desktop adds the repo if needed) with "Remove worktree…" in its "⋯" menu, also for a run whose ticket is done in Jira;
- with no run and no ticket to do, "No tickets assigned to you";
- **In progress**: your tickets in progress in Jira that have no run, except those in a `finished_statuses` status ("To Deliver") (for example once "Remove worktree…" released it before the ticket is done), so that an open ticket assigned to you never drops out of sight; each with Start and "Open in Jira", like a ticket to do;
- **Ready to start** and **Backlog**: your tickets to do, those in a ready status (`ready_statuses`) apart from the backlog (a ticket with a run, finished or not, is left out: its card stands for it until the run is released), by summary, with a small line "KEY · iOS · Backlog" (the platforms of the repos whose `match` rules fit the ticket: title prefix, label or component; none shown when no repo matches), each with Start, and "Open in Jira" in its "⋯" button or its context menu.

Once you click a ticket's Start, its button reads "Starting…" (and cannot be clicked again) until its run shows up, at the skill's first step; it reads Start again after three minutes without a run, or at once when the session could not open.

Every run card has, at the right of its title, a button that opens its session, named after what the run needs: "Answer" (waiting for you), "Follow" (TicketPilot is working on it), "Read the report" (ready for you: it shows the report saved with `tp run-report` in a window of its own, headings, lists, tables and code, selectable, or, for a run tested in the app, its web page with the screenshots in your browser; "Open the session", in the card's "⋯" menu, opens the conversation, resumed when closed; a run with no saved report opens its session), or "Resume" when the session of a run not done yet is closed; the notifications use the same names. Its "⋯" menu has "Open in <editor>" (`repos[].editor`, else by project type among the installed apps: Xcode, which opens the `.xcworkspace` or `.xcodeproj`, Android Studio for Gradle, else Visual Studio Code, Cursor or WebStorm for a `package.json`; left out when none fits) "Show in Finder · <size>" and, for a finished run or a ticket done in Jira, "Remove worktree…"; a run stopped before its worktree (waiting for the go, for example) whose session is closed has "Back to Start…", which forgets the run and lists its ticket again with Start; any other run not finished has "Abandon run…".

A card is titled with the ticket's title: the one the plugin recorded (`tp run-set <id> --title`, at step 1), else the ticket's summary in Jira, else its key (then shown once, as the title, and not repeated in the small line under it); repos read as their platform (ios as iOS, android as Android, web as Web). Runs are listed the most recently updated first; the repo is named after the key only when a ticket has runs in several repos. VoiceOver reads each card with its ticket, the progress as "Step N of 10" with the step, and each button with the ticket it acts on.

### Settings and About

**Settings…** opens a small window with:

- the config file (`~/.config/ticket-pilot/config.json`, or `TICKET_PILOT_CONFIG`), with Open (in your default text editor) and Show in Finder;
- Repositories: one row per repo, its folder's name over "<platform> · <main branch> · <review>" ("Android · delivery · Gerrit"; the platform comes from the repo's name, else from its `match` title prefixes; the full path shows on hover), with a remove button (asks first, removes only its entry from the config, never its folder, and is refused while one of its runs is listed: remove its worktrees first), and "Add repositories…" (as in the banner);
- Open at login;
- "Play a sound when TicketPilot needs you" (on by default: a go, a question, "launch the app" or a ready report plays the default notification sound; a plain end of turn and a new ticket never do);
- "Send a test notification" (with the sound when it is on; when macOS does not allow TicketPilot's notifications, it explains how to allow them and opens System Settings › Notifications), with the current state under it ("Notifications: allowed", "sound off" or "not allowed");
- "Appearance": System (the default, follows macOS), Light or Dark, for the panel and every window of the app;
- Workflow: "JIRA line in the commits" (Ask at the go, Always or Never, saved as `jira_line`; Ask removes the key) and "Show the steps…", a window that says what each of the ten steps does, with "Compare with the other platforms" (`compare_platforms`) under the research and "Offer the test in the app" (`test_in_app`) under the test; unchecking one writes `false` in your config, checking it again removes the key. They apply to the next runs, and are disabled while the config has an error;
- the terminal sessions open in ("Automatic (<the one detected>)" or one of the known terminals installed, or Terminal; the choice is saved as `terminal_app` in your config, every other key kept, and "Automatic" removes the key);
- Diagnostics (every setup check with ✓ or ✗, its detail, its fix command to copy, and "Connect…" when the Atlassian sign-in is missing; the plugin line reads "installed <version> · bundled <version>"; the Repos line says how many repositories were found, or names those whose folder is missing; Settings › Repositories lists them) and Check again, which runs every check again, reloads the config and reads Jira at once ("Checking…" while it runs, then "Checked at <time>").

**About TicketPilot** shows the app icon, its name, the version, the copyright and the license, with no links (the issues are behind Send feedback). Settings, the steps window and About close with ⌘W.

### Jira connection

The app reads Jira only through the Atlassian Remote MCP server (`https://mcp.atlassian.com/v2/mcp`; a sign-in made with an older version of the app, on the v1 endpoint Atlassian removes on 2027-03-01, asks to "Connect Jira" once again), the way Claude Code does, so it also works where an organisation blocks API tokens. Choose "Connect Jira…" in the panel (or in Settings › Jira): your browser opens the Atlassian sign-in and the panel reads "Waiting for Atlassian sign-in…" with Cancel. Once you allow access, the page says to return to TicketPilot and the app checks the setup again and reads your tickets. If Atlassian refuses (an administrator block, a consent not given), the panel shows its message. Settings › Jira shows "Connected as <email>" with Disconnect (deletes the Keychain item, asks Atlassian to revoke the tokens and empties the ticket list; the runs stay). There is no API token: an older config's `jira.email`, `jira.auth` and `jira.keychain_service` are ignored.

Under the hood: OAuth 2.1 with dynamic client registration of a public "TicketPilot" client, PKCE (S256) and a one-shot listener on `127.0.0.1` (random port, closed after the callback or five minutes; it only accepts the callback of this sign-in). The sign-in (client id, access and refresh tokens, expiry) is one Keychain item of the service `ticket-pilot-atlassian-mcp` (this Mac only, readable while it is unlocked), refreshed when it expires, never written to a file or a log. Jira is then read with the server's `getAccessibleAtlassianResources` (the site of `jira.site`), `searchJiraIssuesUsingJql` and `atlassianUserInfo` tools, the only ones the app calls.

When the Keychain refuses to give the stored sign-in, the panel offers "Connect Jira →".

<img src="docs/screenshots/connect-jira-dark.png" alt="The TicketPilot panel on a first launch, asking to connect Jira" width="345">

### Sessions and terminals

Sessions open in the terminal you already use: `terminal_app` if set, otherwise the known terminal hosting a running `claude`, the only known terminal installed, or the app macOS opens `.command` files with (else Terminal); Settings shows which one. The session button of a run card opens its session:

- if it has ended (the plugin's `SessionEnd` hook records this), the app resumes it in a new terminal window;
- if the run has no session, it starts one;
- if the session is still running or waiting, it brings your terminal to the front.

With Ghostty 1.3 or later as your terminal (set as `terminal_app` or detected), a click instead focuses the session's tab: first a tab whose title names the ticket's key (Claude Code titles its tab after the ticket), then one whose folder matches the session (the folder the plugin's hooks last saw it in, then the folder it was started in, which is the one its tab reports). With Ghostty the tab list is authoritative: when no tab matches, the session is considered closed, whatever state it has recorded (a session closed with an older plugin still reads as running), and it is resumed in a new tab. Only when the tab list cannot be read (the scripting call fails) is a session still running or waiting never started a second time: Ghostty is then only brought to the front. Start, too, opens a new Ghostty tab in the repo (the `.command` launcher only if scripting Ghostty fails).

With Orca as your terminal (set as `terminal_app` or detected), TicketPilot drives Orca through its `orca` CLI, the one in Orca's bundle (`Orca.app/Contents/Resources/bin/orca`): Start opens a focused terminal tab, titled `<KEY> · claude`, in the repo's main checkout, launching Orca first when it is not running and adding the repo to Orca when Orca does not know it yet; Orca never creates a worktree, the run keeps the one the skill creates. A click on a run's session button finds its tab by the ticket's key in its title (Orca shows the title Claude Code sets, which keeps the key), even for a run whose session is not recorded yet or for an explicit Resume, so a live session is never started twice, and brings it to the front with `orca terminal switch`; with Orca quit, it is launched first, since its terminals outlive it and come back with it; with no matching tab, the session is resumed in a new tab of the main checkout (the command changes to the session's folder itself). TicketPilot never types into nor closes an Orca tab. When the CLI fails or is missing, an alert says so: Orca cannot run the `.command` launcher, so there is no fallback.

The first time, macOS asks to let TicketPilot control Ghostty (System Settings › Privacy & Security › Automation); without it the app falls back to the behaviour above. A session closed without the `SessionEnd` hook (a killed terminal, an older plugin) still shows as open with a terminal other than Ghostty, and is only detected as closed once the plugin with that hook is installed.

### What it reads and writes

What it reads:

- the run files `runs/*.json` in the state directory (`~/Library/Application Support/ticket-pilot/`, or `TICKET_PILOT_HOME`);
- your config (`~/.config/ticket-pilot/config.json`, or `TICKET_PILOT_CONFIG`);
- your Atlassian sign-in, from the Keychain service `ticket-pilot-atlassian-mcp`. It is never written to a file or a log;
- the disk usage of each finished run's worktree (with `du`), shown in that run's "⋯" menu ("Show in Finder · <size>");
- the number of commits of each finished run (`git rev-list --count --cherry-pick --right-only --no-merges origin/<main_branch>...HEAD`, in its worktree), shown on its card. It never fetches: the count follows `origin/<main_branch>` as your last `git fetch` left it.

What it writes:

- its own state in `app/` inside the state directory (tickets already seen, acknowledged questions, helper scripts);
- your config, only when you connect Jira without one (it creates it with `jira.site` and an empty `repos`, or fills `jira.site` when missing), add or remove a repository or pick a terminal: it adds or removes a `repos` entry, sets or removes `terminal_app`, and keeps every other key in place (the file is rewritten pretty-printed, two spaces);
- when you choose "Remove worktree…" (in the card's "⋯" menu; "Remove from the list…" for a run that never had a worktree, which only deletes its run file and report) for a finished run (or a run whose ticket is done in Jira), after a confirmation that lists what goes: it removes that run's worktree, then its branch and the branch checked out in the worktree when it is another one, then its run file, and stops at the first step git refuses. A worktree with uncommitted changes is kept, and so are the branches and the run file. A branch is deleted when `origin/<main_branch>` has all its commits by content (merged under other hashes, as Gerrit does) or when git sees it merged; any other branch is kept with the run file, but the worktree is already removed at that point; the alert gives the `git branch -D` command to run yourself, then "Remove worktree…" again finishes the job. When git could delete only part of the worktree (files in use by Xcode or a build), it has already forgotten it: the alert says to quit what uses it and choose "Remove worktree…" again, which deletes what is left, but only a folder whose `.git` still points to this repo's record of that worktree, or that the failed removal noted next to the run file (`runs/<KEY>--<repo>.leftover`), since git may have deleted the `.git` link already. It never deletes the repo's main branch or the branch checked out in the repo.
- when you choose "Abandon run…" (in the card's "⋯" menu) for a run not finished, a ticket deleted elsewhere or given up for example: the same removal, after a confirmation in red that also counts the uncommitted files of the worktree, which go with it (`git worktree remove --force`). A branch with commits that are neither merged nor up for review is still kept until you choose "Delete Anyway". A Claude Code session still open on the run (a `claude` process that resumes its session, or that started its ticket from one of its folders) is closed first, and the confirmation says so: left open, it could start the run again. With Orca, its tab (titled with the ticket key, in one of the run's folders) is closed too, once the run is removed: it would only hold a shell.

It only reads Jira: it never transitions a ticket, comments or edits a field. It never launches `claude` without a click: a session starts only when you choose it in the panel. The one exception is the setup check, which runs `claude mcp list` when the app starts and on "Check again" (Settings) to see whether the Atlassian server and the one of a design tool (Figma, Miro, Penpot or Sketch) are connected: Settings › Diagnostics says it tool by tool ("Atlassian connected · Miro connected"), warns only of a tool whose servers all fail, and says "no design tool" without warning when you have none. Installing or updating the plugin runs `claude plugin` commands only after you click its button and confirm the commands listed.

### Permissions and uninstall

The first launch asks to allow notifications (System Settings > Notifications > TicketPilot). The app turns on "Open at login" the first time it starts; you can turn it off in Settings.

Uninstall: uncheck "Open at login" in Settings, quit the app, then delete `/Applications/TicketPilot.app` (and `~/Applications/TicketPilot.app` if an older install left one). Its state in `app/` can be deleted too; the runs are not affected.

The icon source is `app/Resources/AppIcon.svg`; `app/Resources/make-icon.sh` regenerates `app/Resources/AppIcon.icns` from it.

## Replaying your CI review

If your CI runs an automatic review on each change (for example an AI review bot), ticket-pilot can replay it locally on each commit before you send anything, so that the bot has nothing left to comment.

- **Without configuration**: in step 8, the skill looks for the review job in the repo's CI definitions, reads how it builds its context, its prompt, its output schema and its call, and proposes a command that replays it without the publishing step. It runs it only after your yes, and offers to save it as `ci_review_command`.
- **Your own command**: set `repos[].ci_review_command`. Keep the script next to your config file (for example in `~/.config/ticket-pilot/`), not in the repo. It must:
  1. build the same context as the CI job, for the commit `$TP_REV` against `$TP_BASE`;
  2. call the same model with the same prompt, output schema and limits;
  3. print the comments, one per line or as the CI's JSON output;
  4. **never post, comment or vote anywhere**: drop the CI's publishing step;
  5. exit with a non-zero code when the review could not run.

Skeleton, to adapt to what your CI job does:

```sh
#!/bin/sh
set -eu
cd "$TP_WORKTREE"
context=$(mktemp)
trap 'rm -f "$context"' EXIT
{
  git log -1 --format=%B "$TP_REV"
  git diff "$TP_BASE" "$TP_REV"
} > "$context"                       # replace with your CI's own context script
cat path/to/ci-review-prompt "$context" \
  | claude --print --output-format json \
      --json-schema "$(cat path/to/ci-review-schema.json)"
```

Each replay costs what one review of your CI costs, once per commit and per verification pass.

## Safety

**Nothing visible to others without an explicit yes.** Without an explicit yes from you, for that exact action, in that session, the plugin never pushes, opens a pull request or review, posts a comment, votes, transitions or comments on a Jira ticket, sends a message, or does anything else another person can see or that changes a shared system. A yes for one action never covers another. It stops at local commits and prints the command that sends them.

Other guarantees:

- The work happens in a dedicated worktree; your main checkout is never edited.
- New behaviour goes behind a feature toggle, and the toggle OFF behaviour must be proven unchanged.
- Every claim in the report comes with its proof, or is marked as unproven.
- The reviewer reduces the comments your CI review bot will make, but it does not guarantee zero CI bot comments.

## Tests

```sh
/usr/bin/python3 -m unittest discover -s tests -v
swift test --package-path app
```

## License

MIT, see `LICENSE`.
