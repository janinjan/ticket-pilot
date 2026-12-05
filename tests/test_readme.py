import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
README = (ROOT / "README.md").read_text()
DOCS = ROOT / "docs"


def section(title, text=README):
    match = re.search(r"^## %s\n(.*?)(?=^## |\Z)" % re.escape(title), text, re.S | re.M)
    return match.group(1) if match else None


def doc(name):
    return (DOCS / name).read_text()


class ReadmeTests(unittest.TestCase):
    def test_readme_sections(self):
        for title in ("Quick start", "What it does", "Install", "Configure", "Usage", "Safety", "Learn more"):
            self.assertIsNotNone(section(title), title)

    def test_learn_more_links_every_doc(self):
        for name in ("app.md", "usage.md", "configuration.md", "ci-review.md", "development.md"):
            self.assertIn("(docs/%s)" % name, section("Learn more"), name)
            self.assertTrue((DOCS / name).exists(), name)

    def test_screenshots_exist(self):
        for text, folder in ((README, ROOT), (doc("app.md"), DOCS)):
            for path in re.findall(r'<img src="([^"]+)"', text):
                self.assertTrue((folder / path).exists(), path)

    def test_ci_review_replay_is_documented(self):
        replay = doc("ci-review.md")
        self.assertIn("ci_review_command", replay)
        self.assertIn("never post, comment or vote anywhere", replay)
        self.assertIn("$TP_REV", replay)

    def test_install_commands(self):
        install = section("Install")
        self.assertIn("claude plugin install ticket-pilot@ticket-pilot", install)
        self.assertIn("claude plugin marketplace add janinjan/ticket-pilot", install)
        self.assertIn("./install.sh --from-source", install)
        self.assertIn("https://github.com/janinjan/ticket-pilot/releases", install)

    def test_quick_start_installs_then_starts(self):
        quick = section("Quick start")
        self.assertIn("/releases/latest", quick)
        self.assertIn("claude plugin install ticket-pilot@ticket-pilot", quick)
        self.assertIn("/ticket-pilot:start <KEY>", quick)

    def test_no_placeholder_owner_nor_missing_command(self):
        self.assertNotIn("<owner>", README)
        self.assertNotIn("/ticket-pilot:setup", README)

    def test_releasing_is_documented_for_maintainers(self):
        releasing = (ROOT / "docs" / "RELEASING.md").read_text()
        for text in (
            "notarize.sh", "release.yml", "environment", "DEVELOPER_ID_P12_BASE64",
            "DEVELOPER_ID_P12_PASSWORD", "NOTARY_KEY_P8_BASE64", "NOTARY_KEY_ID", "NOTARY_ISSUER_ID",
        ):
            self.assertIn(text, releasing)
        self.assertIn("(RELEASING.md)", doc("development.md"))

    def test_development_documents_the_tests(self):
        development = doc("development.md")
        self.assertIn("/usr/bin/python3 -m unittest discover -s tests -v", development)
        self.assertIn("swift test --package-path app", development)
        self.assertIn("--plugin-dir", development)
        self.assertIsNone(section("Tests"))

    def test_configure_mentions_check(self):
        for configure in (section("Configure"), doc("configuration.md")):
            self.assertIn("config.example.json", configure)
            self.assertIn("~/.config/ticket-pilot/config.json", configure)
            self.assertIn("config-check", configure)

    def test_usage_command(self):
        self.assertIn("/ticket-pilot:start <KEY>", section("Usage"))
        self.assertIn("/ticket-pilot:start <KEY>", doc("usage.md"))

    def test_safety_states_absolute_rule(self):
        safety = section("Safety")
        self.assertIn("Nothing visible to others without an explicit yes", safety)
        self.assertIn("zero", safety)

    def test_what_it_does_lists_ten_steps(self):
        steps = re.findall(r"^\d+\. ", section("What it does"), re.M)
        self.assertEqual(len(steps), 10)

    def test_menu_bar_app_section(self):
        app = doc("app.md")
        self.assertIn("runs/*.json", app)
        self.assertIn("in `app/` inside the state directory", app)
        self.assertIn("never launches `claude` without a click", app)
        self.assertIn("claude mcp list", app)
        self.assertIn("Open at login", app)
        self.assertIn("/Applications/TicketPilot.app", app)
        self.assertNotRegex(README, r"separate, later component")

    def test_installed_plugin_path_is_documented(self):
        configure = section("The installed plugin", doc("configuration.md"))
        self.assertIn("~/.claude/plugins/cache/ticket-pilot/ticket-pilot/<version>/", configure)
        self.assertIn("TP_ROOT", doc("usage.md"))
        self.assertIn("ls -d ~/.claude/plugins/cache/ticket-pilot/ticket-pilot/*/ | sort -V | tail -1", configure)
        self.assertIn('alias tp="$TP_ROOT/bin/tp"', configure)
        self.assertIn('"$TP_ROOT/config.example.json"', configure)
        self.assertIn("--plugin-dir", configure)

    def test_configuration_reference_covers_every_key(self):
        reference = section("Reference", doc("configuration.md"))
        self.assertIsNotNone(reference)
        example = json.loads((ROOT / "config.example.json").read_text())
        keys = set(example)
        for repo in example["repos"]:
            keys.update("repos[]." + key for key in repo)
        keys.update("backend." + key for key in example["backend"])
        keys.update("jira." + key for key in example["jira"])
        keys.update(("poll_minutes", "ready_statuses"))
        for key in keys:
            if key in ("repos", "backend", "jira"):
                continue
            self.assertIn("`%s`" % key, reference, key)


if __name__ == "__main__":
    unittest.main()
