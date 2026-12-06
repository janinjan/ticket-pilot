import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKILL_DIR = os.path.join(ROOT, "skills", "start")
SKILL_PATH = os.path.join(SKILL_DIR, "SKILL.md")
REFERENCES = ["references/test-plan-format.md", "references/commit-splitting.md"]
STEP_HEADING = re.compile(r"^## Step (\d+) — ", re.MULTILINE)
SEND_COMMANDS = ("git push", "git review", "gh pr create")
NOT_RUN_MARKERS = ("do not run", "never run")


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def skill():
    return read(SKILL_PATH)


def frontmatter(text):
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return {}
    fields = {}
    for line in lines[1:]:
        if line.strip() == "---":
            return fields
        key, separator, value = line.partition(":")
        if separator and not line.startswith((" ", "\t")):
            fields[key.strip()] = value.strip().strip('"')
    return {}


def step_sections(text):
    matches = list(STEP_HEADING.finditer(text))
    sections = {}
    for index, match in enumerate(matches):
        end = matches[index + 1].start() if index + 1 < len(matches) else len(text)
        sections[int(match.group(1))] = text[match.start():end]
    return sections


def skill_files():
    return [SKILL_PATH] + [os.path.join(SKILL_DIR, name) for name in REFERENCES]


class StartSkillTests(unittest.TestCase):
    def test_frontmatter(self):
        fields = frontmatter(skill())
        self.assertEqual(fields.get("name"), "start")
        self.assertIn("Jira ticket", fields.get("description", ""))
        self.assertEqual(fields.get("argument-hint"), "<JIRA-KEY>")

    def test_has_ten_step_headings(self):
        numbers = [int(number) for number in STEP_HEADING.findall(skill())]
        self.assertEqual(numbers, list(range(1, 11)))

    def test_absolute_rule_first(self):
        text = skill()
        step_one = text.index("## Step 1 — ")
        rule = text.lower().find("nothing visible to others without an explicit yes")
        self.assertNotEqual(rule, -1, "absolute rule is missing")
        self.assertLess(rule, step_one)
        head = text[:step_one].lower()
        for action in ["push", "pull request", "comment", "vote", "jira transition", "slack message"]:
            with self.subTest(action=action):
                self.assertIn(action, head)

    def test_each_step_records_progress(self):
        sections = step_sections(skill())
        self.assertEqual(sorted(sections), list(range(1, 11)))
        for number, section in sections.items():
            with self.subTest(step=number):
                self.assertRegex(section, r'tp"? run-step <id> %d\b' % number)

    def test_waits_are_recorded(self):
        text = skill()
        for kind in ["go", "question", "launch_app"]:
            with self.subTest(kind=kind):
                self.assertRegex(text, r'tp"? run-wait <id> %s "' % kind)

    def test_never_pushes(self):
        for path in skill_files():
            for number, line in enumerate(read(path).split("\n"), start=1):
                lowered = line.lower()
                if any(command in lowered for command in SEND_COMMANDS):
                    with self.subTest(file=os.path.relpath(path, ROOT), line=number):
                        self.assertTrue(
                            any(marker in lowered for marker in NOT_RUN_MARKERS),
                            "send command without 'do not run': %s" % line,
                        )

    def test_co_authored_by_is_allowed_unless_forbidden(self):
        section = step_sections(skill())[8]
        self.assertIn("you may add the `Co-Authored-By` line", section)
        self.assertIn("unless the repo's conventions or the user's instructions forbid it", section)
        self.assertNotIn("never add co-authored-by", skill().lower())

    def test_commit_size_used_before_commit(self):
        section = step_sections(skill())[8]
        size = section.find("commit-size --staged")
        commit = section.find("git commit")
        self.assertNotEqual(size, -1, "step 8 must measure staged changes")
        self.assertNotEqual(commit, -1, "step 8 must show the commit command")
        self.assertLess(size, commit)

    def test_the_app_test_can_be_left_to_the_user(self):
        text = skill()
        go = step_sections(text)[1]
        self.assertIn("--app-test yes", go)
        self.assertIn("--app-test no", go)
        # Whether it can drive the app is checked, never asked.
        self.assertIn("never ask the user", go)
        self.assertIn("ToolSearch", go)
        self.assertIn("by what they do, not by a name", go)
        app_test = step_sections(text)[9]
        self.assertIn("`app_test` is false", app_test)
        self.assertIn("left to the user", app_test)
        after = text[text.index("## After the report"):text.index("## Resume")]
        self.assertIn("--app-test yes", after)

    def test_the_test_in_the_app_comes_between_the_commits_and_the_report(self):
        text = skill()
        sections = step_sections(text)
        self.assertTrue(sections[8].startswith("## Step 8 — Commits"))
        self.assertTrue(sections[9].startswith("## Step 9 — Test in the app"))
        self.assertTrue(sections[10].startswith("## Step 10 — Report"))
        self.assertRegex(sections[10], r'tp"? run-done <id>')
        self.assertNotRegex(sections[9], r'tp"? run-done <id>')
        # In test only, the test runs before the report too, whatever the setting.
        test_only = text[text.index("## Test only"):text.index("## After the report")]
        self.assertLess(test_only.index('tp" run-step <id> 9'), test_only.index('tp" run-step <id> 10'))
        self.assertIn("whatever `app_test` says", test_only)
        self.assertIn("without running again the test already done", test_only)

    def test_the_test_is_asked_once_the_commits_are_ready(self):
        text = skill()
        app_test = step_sections(text)[9]
        # One question, recorded, and the report waits for the answer.
        self.assertRegex(app_test, r'tp"? run-wait <id> question "<in the user\'s language: the commits are ready; test in the app now\?')
        self.assertIn("except in test only", app_test)
        self.assertIn("--app-test no` and go on with step 10", app_test)
        self.assertIn("go on with step 10", app_test[:app_test.index("For the whole step")])
        report = step_sections(text)[10]
        self.assertNotIn("run-wait", report)
        self.assertIn("a no to its question", report)
        # Nothing is offered after the report any more.
        self.assertNotIn("test_offer", text)
        self.assertNotIn("--test-offer", text)

    def test_a_tested_run_hands_over_its_report_as_a_page(self):
        sections = step_sections(skill())
        self.assertIn("cite it in the test plan next to the result by its file name", sections[9])
        report = sections[10]
        self.assertIn("also writes the report as a web page", report)
        self.assertIn("give that path to the user after the report", report)

    def test_a_late_test_fixes_with_a_fixup(self):
        app_test = step_sections(skill())[9]
        self.assertIn("short path", app_test)
        self.assertIn("rev-parse --abbrev-ref @{upstream}", app_test)
        self.assertLess(app_test.index("@{upstream}"), app_test.index("as a fixup into the commit"))
        self.assertIn("verify the whole chain as step 8 does", app_test)
        self.assertIn("run the failing case again", app_test)
        after = skill()[skill().index("## After the report"):skill().index("## Resume")]
        self.assertIn("short path of step 9 point 8", after)

    def test_resume_goes_by_the_step_name(self):
        text = skill()
        resume = text[text.index("## Resume"):]
        self.assertIn("`step_name`", resume)
        self.assertIn("never trust the number `step` alone", resume)
        self.assertIn("without `steps_order`", resume)
        self.assertIn("do not run step 9 again", resume)

    def test_a_merged_ticket_can_be_tested_in_the_app_only(self):
        text = skill()
        self.assertIn("--test-only yes", step_sections(text)[1])
        self.assertIn("already on `origin/<main_branch>`", step_sections(text)[3])
        only = text[text.index("## Test only"):text.index("## After the report")]
        self.assertIn("worktree add --detach", only)
        self.assertIn('not applicable: test only', only)
        self.assertIn("no command to send a branch", only)
        # Switching both ways, at any step, in the same run.
        self.assertIn("at any step", only)
        self.assertIn("fixed in this same run", only)
        self.assertIn("--test-only no", only)
        self.assertIn("gives up the fix", only)

    def test_an_unanswered_question_is_never_a_decision(self):
        text = skill()
        rule = text[text.index("**Questions.**"):text.index("**Proof.**")]
        self.assertIn("is neither a yes nor a no", rule)
        self.assertIn("never write that the user decided", rule)

    def test_the_report_is_rewritten_whole_and_new_work_reopens_the_run(self):
        text = skill()
        after = text[text.index("## After the report"):text.index("## Resume")]
        self.assertIn("never edit the saved report file", after)
        self.assertIn("More testing in the app after the report", after)
        self.assertIn("numbered again in one plan", after)
        report = step_sections(text)[10]
        self.assertIn("only when there are commits to send", report)

    def test_a_naming_rule_of_the_user_wins_over_not_renaming_tests(self):
        self.assertIn("unless the change makes one fall under a naming rule", step_sections(skill())[6])

    def test_step_four_always_shows_its_table(self):
        compare = step_sections(skill())[4]
        self.assertIn("Show the table to the user before step 5", compare)

    def test_jira_line_only_when_validated(self):
        text = skill()
        self.assertIn("--jira-line", text)
        self.assertIn("JIRA: <KEY>", step_sections(text)[8])

    def test_the_go_follows_the_workflow_settings(self):
        text = skill()
        for key in ("`jira_line`", "`compare_platforms`", "`test_in_app`"):
            self.assertIn(key, text[text.index("**The config.**"):text.index("**Settings worked out.**")])
        go = step_sections(text)[1]
        # The JIRA question is asked only on ask; always and never apply without a question.
        self.assertIn("on `ask`, ask in the same message", go)
        self.assertIn("on `always` or `never`, no question", go)
        self.assertIn("without a yes or the setting `always`", go)
        self.assertIn("When the config's `test_in_app` is false, no check", go)
        # The test is asked once the commits are ready, never at the go.
        self.assertIn("asked once the commits are ready (step 9), never at the go", go)
        self.assertNotIn("whether they run the cases with you", go)
        # One line says what the run applies, and the go can change it for this run only.
        self.assertIn("The settings line", go)
        self.assertRegex(go, r'tp"? run-wait <id> go "<in the user\'s language: one-line summary \+ the settings line')
        self.assertIn("for this run only, never the config", go)
        self.assertIn("--compare-platforms yes", go)

    def test_research_without_comparison_keeps_the_ticket_repo(self):
        text = skill()
        research = step_sections(text)[3]
        self.assertIn('tp" run-show <id>', research)
        self.assertIn("skip items 1 and 2", research)
        self.assertIn("run item 6 on the ticket's repo only", research)
        self.assertIn("keep items 3, 4 and 5", research)
        self.assertIn("only a **Ticket** column", step_sections(text)[4])
        self.assertIn("not applicable without comparison", step_sections(text)[4])
        self.assertIn('"not compared (setting)"', step_sections(text)[10])
        resume = text[text.index("## Resume"):]
        self.assertIn("`compare_platforms` and `app_test`", resume)

    def test_worked_out_settings_are_saved_only_on_a_yes_at_the_end(self):
        text = skill()
        self.assertIn("**Settings worked out.**", text)
        # Asked once the commits are verified, before the test in the app and the report.
        commits = step_sections(text)[8]
        self.assertIn('bin/tp" config-set', commits)
        self.assertIn("save these settings for the next tickets", commits)
        self.assertIn("before the test in the app", commits)
        self.assertNotIn("save these settings", step_sections(text)[10])
        # Only launch_skill, learned by the test, is offered in step 9.
        app_test = step_sections(text)[9]
        self.assertIn('config-set --repo <repo-name> launch_skill', app_test)
        self.assertLess(app_test.index("launch_skill \""), app_test.rindex("go on with step 10"))
        self.assertIn("Never save one during the run", text)

    def test_run_is_done_at_the_end(self):
        self.assertRegex(step_sections(skill())[10], r'tp"? run-done <id>')

    def test_references_exist_and_are_linked(self):
        text = skill()
        for name in REFERENCES:
            with self.subTest(reference=name):
                self.assertTrue(os.path.isfile(os.path.join(SKILL_DIR, name)))
                self.assertIn(name, text)

    def test_references_are_used_at_their_steps(self):
        sections = step_sections(skill())
        self.assertIn("references/test-plan-format.md", sections[9])
        self.assertIn("references/commit-splitting.md", sections[8])

    def test_reviewer_input_missing_is_not_a_pass(self):
        texts = {
            "step 8": step_sections(skill())[8],
            "commit-splitting": read(os.path.join(SKILL_DIR, "references/commit-splitting.md")),
        }
        for name, text in texts.items():
            with self.subTest(source=name):
                self.assertIn("a reason not starting with `INPUT MISSING:`", text)
                self.assertIn("re-run the reviewer", text)

    def test_split_unstages_before_first_commit(self):
        section = step_sections(skill())[8]
        measure = section.find("git add -A")
        unstage = section.find('git -C "<worktree>" reset -q')
        self.assertNotEqual(unstage, -1, "step 8 must unstage before splitting")
        self.assertLess(measure, unstage)
        reference = read(os.path.join(SKILL_DIR, "references/commit-splitting.md"))
        self.assertIn('git -C "<worktree>" reset -q', reference)

    def test_resume_and_prepare_reuse_the_run_worktree(self):
        text = skill()
        resume = text[text.index("## Resume"):]
        self.assertIn("only if they are recorded", resume)
        self.assertNotIn("If the run was waiting", resume)
        prepare = step_sections(text)[2]
        self.assertIn("belongs to this run", prepare)
        self.assertIn("reuse it", prepare)
        self.assertRegex(prepare, r'tp"? run-wait <id> question "')

    def test_resume_recomputes_the_base_commit(self):
        text = skill()
        command = re.search(r"`(git -C \"<worktree>\" merge-base [^`]+)`", step_sections(text)[2])
        self.assertIsNotNone(command, "step 2 must compute <base> with merge-base")
        resume = text[text.index("## Resume"):]
        recompute = resume.find(command.group(1))
        self.assertNotEqual(recompute, -1, "resume must recompute <base> as step 2 does")
        self.assertIn("step 3 or later", resume)
        self.assertLess(recompute, resume.index("restart it with `run-step`"))

    def test_ticket_key_is_normalized_and_validated(self):
        from ticket_pilot import runs
        head = skill()[:skill().index("## Absolute rule")]
        self.assertIn("first word", head)
        self.assertIn("uppercase", head)
        self.assertIn("`%s`" % runs.KEY_PATTERN, head)
        self.assertIn("stop", head)
        self.assertIn("`/ticket-pilot:start <KEY>`", head)

    def test_merged_code_is_read_from_the_remote_branch(self):
        section = step_sections(skill())[3]
        self.assertIn('git -C "<repo>" log origin/<main_branch> --grep', section)
        self.assertIn('git -C "<repo>" grep', section)
        self.assertIn("never their working tree", section)

    def test_absolute_rule_has_a_catch_all(self):
        text = skill()
        head = text[:text.index("## Step 1 — ")].lower()
        self.assertIn("any other action that someone else can see or that changes a shared system", head)
        self.assertIn("nothing visible to others without an explicit yes", step_sections(text)[3].lower())


    def test_test_plan_format_forbids_code_references(self):
        text = read(os.path.join(SKILL_DIR, "references", "test-plan-format.md")).lower()
        self.assertIn("no code references", text)
        for word in ("file paths", "path:line", "endpoint paths", "backticks"):
            self.assertIn(word, text)

    def test_test_plan_example_has_no_code(self):
        text = read(os.path.join(SKILL_DIR, "references", "test-plan-format.md"))
        example = text[text.index("## Example"):].split("```")[1]
        self.assertNotIn("`", example)
        self.assertIsNone(re.search(r"\w/\w", example))
        self.assertIsNone(re.search(r":\d+", example))

    def test_research_looks_for_local_work_in_progress(self):
        section = step_sections(skill())[3]
        self.assertIn("Local work in progress", section)
        self.assertIn("for-each-ref refs/heads --sort=-committerdate", section)
        self.assertIn('git -C "<repo>" log --branches --not origin/<main_branch> --source -i --grep', section)
        self.assertIn('git -C "<repo>" log origin/<main_branch>..<branch> -i -G "<term>" --oneline', section)
        self.assertIn('git -C "<repo>" diff origin/<main_branch>...<branch> | grep -i "<term>"', section)
        self.assertNotIn('grep -l "<term>" <branch>', section)
        self.assertIn("A candidate branch is", section)
        self.assertIn("branch names", section)
        self.assertIn("Exclude the run's own branch", section)
        self.assertIn("nothing reads", section)
        self.assertRegex(section, r'tp"? run-wait <id> question "<in the user\'s language: is branch')
        self.assertIn("primary reference", section)
        self.assertIn("not as merged", section)

    def test_compare_table_has_a_local_branch_column(self):
        self.assertIn("Local branch", step_sections(skill())[4])

    def test_app_test_never_touches_a_user_launched_app(self):
        section = step_sections(skill())[9].lower()
        whole_step = section[:section.index("\n1. ")]
        self.assertIn("never install, reinstall, rebuild or relaunch", whole_step)
        self.assertIn("means ready, not permission", whole_step)
        self.assertIn("debug menu", section)
        self.assertIn("never edit generated or shipped config files", section)

    def test_app_test_uses_the_platform_commands_without_a_launch_skill(self):
        section = step_sections(skill())[9]
        for command in ("./gradlew", "adb", "emulator -avd", "xcrun simctl install", "xcrun simctl launch"):
            self.assertIn(command, section)
        # Driving needs a device server on iOS: simctl cannot tap.
        self.assertIn("mobile-mcp", section)
        self.assertIn("never ask the user to grant system permissions", section)

    def test_toggles_are_set_at_launch_when_the_app_reads_them(self):
        section = step_sections(skill())[9]
        self.assertIn("SIMCTL_CHILD_", section)
        self.assertIn(".xcscheme", section)
        self.assertIn("relaunch with the toggle OFF", section)

    def test_app_test_accepts_consent_screens_and_keeps_its_simulator(self):
        section = step_sections(skill())[9]
        self.assertIn("cookie or consent screen", section)
        self.assertIn("unless the ticket is about it", section)
        self.assertIn("reinstall over it, keeping its data", section)
        self.assertIn("xcrun simctl create ticket-pilot", section)
        self.assertIn("never an existing simulator of the user's, booted or not", section)
        self.assertIn('bin/tp" run-shots <id>', section)

    def test_app_test_runs_the_shipped_app_built_from_the_worktree(self):
        section = step_sections(skill())[9]
        self.assertIn("never a module's demo app", section)
        self.assertIn("never production", section)
        self.assertIn("never ask for a password", section)
        self.assertIn("built from the worktree", section)

    def test_app_test_checks_the_network_itself_and_covers_neighbours(self):
        section = step_sections(skill())[9]
        self.assertIn("export the captured traffic", section)
        self.assertIn("never ask the user what a rule does", section)
        self.assertIn("neighbouring toggles", section)
        self.assertIn("going back", section)
        self.assertIn("only for what you cannot drive", section)

    def test_app_test_rebuilds_cleanly_and_taps_elements(self):
        section = step_sections(skill())[9]
        self.assertIn("reset what the repo injects or caches", section)
        self.assertIn("tap the element itself", section)
        self.assertIn("never coordinates from an older screenshot", section)
        self.assertIn('"from the code"', section)

    def test_app_test_checks_the_proxy_rules(self):
        section = step_sections(skill())[9]
        self.assertIn("proxy's active rules", section)
        self.assertRegex(section, r'tp"? run-wait <id> question "<in the user\'s language: [^"]*disabl')
        self.assertIn("Never leave a rule you enabled active", section)
        plan = read(os.path.join(SKILL_DIR, "references", "test-plan-format.md"))
        self.assertIn("real (unaltered) traffic", plan)

    def test_autonomy_rule_before_questions(self):
        text = skill()
        self.assertIn("**Autonomy.**", text)
        self.assertLess(text.index("**Autonomy.**"), text.index("**Questions.**"))
        for needle in ("the app you drive", "My ads", "run-shell", "genuinely cannot obtain", "what you already tried"):
            self.assertIn(needle, text)
        sections = step_sections(text)
        for number in (2, 6, 9):
            self.assertIn("autonomy rule", sections[number])
        self.assertIn("never ask the user to confirm that no rule is active", sections[9])

    def test_user_language_and_register_everywhere(self):
        text = skill()
        head = text[:text.index("## Absolute rule")]
        self.assertIn("only in the language decided at the start", head)
        self.assertIn("language and register", head)
        self.assertIn("progress narration", head)
        self.assertIn('a one-word reply ("go", "ok", "yes") never changes it', head)
        self.assertIn("never paste or echo them", head)
        self.assertIn("CLAUDE.md, memory", head)
        self.assertIn("write the report in the user's language", step_sections(text)[3])

    def test_checklist_tool_fallback_is_silent(self):
        text = skill()
        startup = text[text.index("## Start-up"):text.index("## Step 1 — ")]
        self.assertIn("When the task tool is not available", startup)
        self.assertIn("do not mention it to the user", startup)
        self.assertIn("`run-step` only", startup)

    def test_every_question_is_recorded_with_its_text(self):
        text = skill()
        head = text[:text.index("## Start-up")]
        self.assertIn("Every question to the user", head)
        self.assertIn('tp" run-wait <id> <kind> "<the question text, in the user\'s language>"', head)
        self.assertIn("never an empty text", head)

    def test_question_templates_are_in_the_user_language(self):
        text = skill()
        templates = re.findall(r'tp"? run-wait <id> (\w+) "([^"]*)"', text)
        self.assertGreaterEqual(len(templates), 6)
        for kind, template in templates:
            with self.subTest(kind=kind, template=template):
                self.assertTrue(template.startswith("<"), "template must be a placeholder")
                self.assertIn("in the user's language", template)
        self.assertNotIn("to the commits?", text)
        self.assertNotIn("is taken; use", text)

    def test_resume_checklist_only_with_the_task_tool(self):
        resume = skill()[skill().index("## Resume"):]
        self.assertIn("Recreate the checklist when the task tool is available", resume)

    def test_missing_key_lists_the_runs(self):
        text = skill()
        head = text[:text.index("## Absolute rule")]
        self.assertRegex(head, r'tp"? run-list')
        startup = text[text.index("## Start-up"):text.index("## Step 1 — ")]
        self.assertIn("Not inside a git repo", startup)
        self.assertRegex(startup, r'tp"? run-list')

    def test_ticket_title_is_recorded_in_step_one(self):
        self.assertRegex(step_sections(skill())[1], r'tp"? run-set <id> --title "')

    def test_requests_are_recorded_and_reused_on_resume(self):
        text = skill()
        self.assertRegex(step_sections(text)[1], r'tp"? run-set <id> --request "')
        resume = text[text.index("## Resume"):]
        self.assertIn("recorded `requests`", resume)

    def test_feedback_after_the_report_reopens_the_run(self):
        text = skill()
        after = text[text.index("## After the report"):text.index("## Resume")]
        reopen = after.find('tp" run-step <id> 5')
        done = after.find('tp" run-done <id>', reopen)
        self.assertNotEqual(reopen, -1, "a code change after the report must reopen the run")
        self.assertNotEqual(done, -1, "the reopened run must be closed again")
        self.assertIn("reviewer and auditor", after)

    def test_more_testing_after_the_report_closes_the_run_again(self):
        text = skill()
        after = text[text.index("## After the report"):text.index("## Resume")]
        more = after[after.index("More testing in the app"):]
        more = more[:more.index("\n")]
        self.assertLess(more.index('tp" run-step <id> 9'), more.index("run-report"))
        self.assertLess(more.index("run-report"), more.index('tp" run-done <id>'))

    def test_each_commit_regenerates_untracked_files(self):
        self.assertIn("regenerate what git does not track", step_sections(skill())[8])
        reference = read(os.path.join(SKILL_DIR, "references/commit-splitting.md"))
        self.assertIn("regenerate what git does not track", reference)
        self.assertIn("""--exec '"<plugin-root>/bin/tp" run-shell <id> "<setup> && """, reference)

    def test_app_test_never_builds_its_own_driving_tool(self):
        section = step_sections(skill())[9]
        self.assertIn("never write your own tooling to drive the app", section)
        self.assertIn("system permissions", section)

    def test_ci_review_is_replayed_on_each_commit(self):
        sections = step_sections(skill())
        self.assertIn("it is not the CI review itself", sections[7])
        step_nine = sections[8]
        self.assertIn('TP_REV=<sha> TP_BASE=<base> TP_WORKTREE="<worktree>" <ci_review_command>', step_nine)
        self.assertIn("If it can post, comment or vote anywhere, do not run it", step_nine)
        self.assertIn("never a pass", step_nine)
        self.assertIn("the CI review was not replayed", sections[10])
        reference = read(os.path.join(SKILL_DIR, "references/commit-splitting.md"))
        self.assertIn("replay the CI review on that commit", reference)

    def test_ci_review_job_is_found_when_not_configured(self):
        step_nine = step_sections(skill())[8]
        self.assertIn("**Without `ci_review_command`**", step_nine)
        self.assertIn("without the publishing step", step_nine)
        self.assertRegex(step_nine, r'tp"? run-wait <id> question "<in the user\'s language: the CI review job found')
        self.assertIn("never into the repo or the worktree", step_nine)
        self.assertIn("a job only **referenced** there", step_nine)
        self.assertIn("ask before cloning it", step_nine)
        self.assertIn("also runs locally", step_nine)

    def test_skill_reads_the_repo_memory_itself(self):
        text = skill()
        head = text[:text.index("## Start-up")]
        self.assertIn("The user's memory for this repo", head)
        self.assertIn("every non-alphanumeric character replaced by `-`", head)
        self.assertIn("a rule of the memory wins over a default of this skill", head)

    def test_commit_subject_is_never_generic(self):
        section = step_sections(skill())[8]
        self.assertIn("Never a generic word", section)

    def test_unread_sources_are_asked_not_guessed(self):
        section = step_sections(skill())[1]
        self.assertIn("never guess its content, not even from the description", section)
        self.assertIn("ask the user to paste each unread source", section)

    def test_design_links_are_read_whatever_the_design_tool(self):
        section = step_sections(skill())[1]
        self.assertIn("every design link (Figma, Miro or another design tool) with the tool that opens it", section)
        self.assertNotIn("every Figma link", section)

    def test_report_has_a_coverage_list(self):
        text = skill()
        self.assertIn("Coverage", step_sections(text)[10])
        self.assertIn("Coverage", step_sections(text)[9])

    def test_worktree_commands_go_through_run_shell(self):
        text = skill()
        self.assertIn('"<plugin-root>/bin/tp" run-shell <id>', text)
        self.assertIn("run-shell", step_sections(text)[2])
        self.assertNotIn('eval "$("<plugin-root>/bin/tp" run-env', text)
        splitting = read(os.path.join(SKILL_DIR, "references/commit-splitting.md"))
        self.assertIn("run-shell <id>", splitting)
        self.assertIn("git rebase --exec", splitting)
        self.assertNotIn('eval "$(', splitting)

    def test_command_output_goes_to_a_log_before_it_is_read(self):
        text = skill()
        self.assertIn('> "${TMPDIR:-/tmp}/tp-<id>.log" 2>&1', text)
        self.assertIn("never cut it on the way", text)
        self.assertIn("running the command again only to see its error is never needed", text)

    def test_language_is_recorded_and_checked_before_every_message(self):
        text = skill()
        self.assertRegex(text, r'tp"? run-set <id> --language <code>')
        self.assertIn("On resume, read `language`", text)
        self.assertIn("Before EVERY message to the user", text)
        for word in ("status summaries", "errors and blockers", "never paste or echo"):
            self.assertIn(word, text)


if __name__ == "__main__":
    unittest.main()
