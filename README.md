# ticket-pilot

A Claude Code plugin that turns an assigned Jira ticket into verified, review-ready commits.

You give it a ticket key. It reads everything linked to the ticket, waits for your go, then works in a dedicated git worktree and stops at local commits, a test plan and a report. It never sends anything to anyone on its own. A macOS menu bar app lists your tickets and runs, and tells you when a run needs you.

<img src="docs/screenshots/overview.png" alt="TicketPilot: connecting Jira, the terminals runs open in (Ghostty, Orca, iTerm, Warp, WezTerm, kitty, Terminal), stopping a run or removing the worktree of a finished one, and the panel with the runs and the tickets to start" width="900">

## Quick start

1. Download `TicketPilot-<version>.zip` from the [latest release](https://github.com/janinjan/ticket-pilot/releases/latest), move `TicketPilot.app` to `/Applications` and open it. It offers to install the Claude Code plugin it carries. Without the app, install the plugin alone:

   ```sh
   claude plugin marketplace add janinjan/ticket-pilot
   claude plugin install ticket-pilot@ticket-pilot
   ```

2. In the app, choose "Connect Jira →", then "Add your repositories →".
3. Click Start on a ticket in the app: it opens Claude Code in the right repository. Or, in Claude Code, from one of your repositories: `/ticket-pilot:start <KEY>`.

## What it does

A run goes through 10 steps. Two of them can be turned off in the app's steps window: the comparison with the other platforms (step 3) and the check of the change on a simulator or emulator (step 9).

1. Understand: read the ticket and every linked source, list the requests and wait for your go.
2. Prepare: sync the repo and create a worktree and a branch of its own.
3. Research: the backend contract, precedents, the architecture and, optionally, the other platforms.
4. Compare and decide: one question per real divergence.
5. Implement: the change behind a feature toggle, with its tests.
6. Verify: build, tests, and the toggle OFF behaviour unchanged.
7. Review and audit: a reviewer and an auditor read the whole change.
8. Commits: Conventional Commits, split by size, each one verified.
9. Test in the app: optionally, build and launch your app on a simulator or emulator and run the test plan there.
10. Report: what was done, with its proofs, and the command that sends the branch.

<img src="docs/screenshots/steps.png" alt="The steps window of TicketPilot: the ten steps, with the comparison with the other platforms and the test in the app each turned on by a switch" width="460">

## Install

Requirements: macOS 14 or later, git, and `/usr/bin/python3` (`xcode-select --install`). The Atlassian MCP server and the one of your design tool (Figma, Miro…) are recommended, to read tickets and designs.

- **The app**: from the [releases](https://github.com/janinjan/ticket-pilot/releases), signed and notarized. To build it from a checkout instead: `./install.sh --from-source`.
- **The plugin alone**: `claude plugin marketplace add janinjan/ticket-pilot`, then `claude plugin install ticket-pilot@ticket-pilot`.

## Configure

The app writes the config for you. Without it, copy `config.example.json` to `~/.config/ticket-pilot/config.json`, fill in your Jira site and your repositories, and check it with `tp config-check`.

You can plug in your own tools: the skill that builds and launches your app (`launch_skill`), your reviewer and auditor agents (`reviewer_agent`, `auditor_agent`), your team guidelines (`guidelines`), your setup command and a local replay of your CI review. Every key is in [docs/configuration.md](docs/configuration.md).

Runs open in the terminal you already use, found on its own, or the one you pick in Settings: Ghostty, Orca, iTerm, Warp, WezTerm, kitty or Terminal. For a terminal not in that list, write its app name in your config, for example `"terminal_app": "MyTerminal"` (Settings › Config › Open); it works if that terminal can run a `.command` file.

## Usage

```
/ticket-pilot:start <KEY>
```

The skill asks for your go, then for an answer only when it cannot find it itself. A stopped run can be resumed. Details: [docs/usage.md](docs/usage.md).

## Safety

**Nothing visible to others without an explicit yes.** Without an explicit yes from you, for that exact action, in that session, the plugin never pushes, opens a pull request or review, posts a comment, votes, transitions or comments on a Jira ticket, sends a message, or does anything else another person can see or that changes a shared system. A yes for one action never covers another. It stops at local commits and prints the command that sends them.

- The work happens in a dedicated worktree; your main checkout is never edited.
- New behaviour goes behind a feature toggle, and the toggle OFF behaviour must be proven unchanged.
- Every claim in the report comes with its proof, or is marked as unproven.
- The reviewer reduces the comments your CI review bot will make, but it does not guarantee zero CI bot comments.

## Learn more

- [The menu bar app](docs/app.md): the panel, Settings, the Jira connection, sessions and terminals, what it reads and writes.
- [Usage](docs/usage.md): the go, the test in the app, the report and the `tp` commands.
- [Configuration](docs/configuration.md): the installed plugin and every config key.
- [Replaying your CI review](docs/ci-review.md) locally, before you send anything.
- [Development](docs/development.md): running from a checkout, the tests and publishing a build.

## License

MIT, see `LICENSE`.
