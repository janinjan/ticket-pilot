# Replaying your CI review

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
