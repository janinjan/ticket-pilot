import unittest

from ticket_pilot import report_page


def render(markdown, shots=()):
    return report_page.render(
        markdown, title="ABC-1 — Show the distance", subtitle="ios · abc-1", shots_folder="ABC-1--ios.screenshots",
        shots=list(shots), language="fr",
    )


class ReportPageTests(unittest.TestCase):
    def test_the_report_is_rendered_whole(self):
        page = render(
            "# Report\n\nThe **requests**, see [the ticket](https://example.com/browse/ABC-1?a=1&b=2).\n\n"
            "## Commits\n\n- `abc123` feat(distance): show it\n  on two lines\n  - nested\n- second\n\n"
            "1. first\n2. second\n\n"
            "| Case | Result |\n|---|---|\n| 1 | ✅ |\n\n"
            "> a quote\n\n```\nlet x = 1 < 2\n```\n\n---\n"
        )
        self.assertIn('<html lang="fr">', page)
        self.assertIn("<header><h1>ABC-1 — Show the distance</h1><p>ios · abc-1</p></header>", page)
        # The report's headings come under the page title.
        self.assertIn("<h2>Report</h2>", page)
        self.assertIn("<h3>Commits</h3>", page)
        self.assertIn("<strong>requests</strong>", page)
        self.assertIn('<a href="https://example.com/browse/ABC-1?a=1&amp;b=2">the ticket</a>', page)
        self.assertIn("<ul><li><code>abc123</code> feat(distance): show it on two lines<ul><li>nested</li></ul></li><li>second</li></ul>", page)
        self.assertIn("<ol><li>first</li><li>second</li></ol>", page)
        self.assertIn("<table><thead><tr><th>Case</th><th>Result</th></tr></thead><tbody><tr><td>1</td><td>✅</td></tr></tbody></table>", page)
        self.assertIn("<blockquote><p>a quote</p></blockquote>", page)
        self.assertIn("<pre><code>let x = 1 &lt; 2</code></pre>", page)
        self.assertIn("<hr>", page)

    def test_text_is_escaped_and_only_web_links_are_kept(self):
        page = render("<script>alert(1)</script> [x](javascript:alert(1))")
        self.assertNotIn("<script>alert", page)
        self.assertIn("&lt;script&gt;", page)
        self.assertNotIn('href="javascript', page)

    def test_each_screenshot_shows_where_it_is_cited(self):
        page = render(
            "| Case | Result |\n|---|---|\n| 1. Toggle ON | ✅ case-1-toggle-on.png |\n\n"
            "- 2. Toggle OFF ✅ (`/state/runs/ABC-1--ios.screenshots/Case-2-off.PNG`)\n- missing.png stays text\n",
            shots=["case-1-toggle-on.png", "Case-2-off.PNG", "extra.png"],
        )
        cell = page[page.index("<td>✅"):page.index("</td>", page.index("<td>✅"))]
        self.assertIn('<img src="ABC-1--ios.screenshots/case-1-toggle-on.png"', cell)
        self.assertIn('href="ABC-1--ios.screenshots/Case-2-off.PNG"', page)
        self.assertNotIn("/state/runs/", page)
        self.assertIn("missing.png stays text", page)
        # A screenshot the report does not cite is not lost: it is shown at the end.
        end = page[page.index("<h2>Screenshots</h2>"):]
        self.assertIn("extra.png", end)
        self.assertNotIn("case-1-toggle-on.png", end)

    def test_no_gallery_when_every_screenshot_is_cited(self):
        self.assertNotIn("<h2>Screenshots</h2>", render("✅ a.png", shots=["a.png"]))


if __name__ == "__main__":
    unittest.main()
