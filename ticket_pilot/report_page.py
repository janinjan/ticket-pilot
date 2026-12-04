"""The report of a run tested in the app, as a web page: the whole report, each screenshot shown where the
report cites it, the ones it does not cite at the end. Markdown is read in the subset the skill writes:
headings, paragraphs, nested lists, tables, quotes, fenced code, `code`, **bold** and links."""
from __future__ import annotations

import html
import re

SHOT_PATTERN = re.compile(r"(?:[^\s`|()<>\"']*/)?([A-Za-z0-9][A-Za-z0-9._-]*\.(?:png|jpe?g|gif|webp))", re.IGNORECASE)
_LIST_ITEM = re.compile(r"^(\s*)([-*+]|\d+[.)])\s+(.*)$")
_TABLE_SEPARATOR = re.compile(r"^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\s*$")
_LINK = re.compile(r"\[([^\]]+)\]\((https?://[^\s)]+)\)")
_BOLD = re.compile(r"\*\*(.+?)\*\*")

STYLE = """
:root { color-scheme: light dark; --line: #d0d0d5; --soft: #f4f4f6; --text: #1d1d1f; --muted: #6e6e73; }
@media (prefers-color-scheme: dark) { :root { --line: #3a3a3c; --soft: #1c1c1e; --text: #f5f5f7; --muted: #a1a1a6; } }
body { font: 15px/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: var(--text);
       max-width: 980px; margin: 2rem auto; padding: 0 1.25rem; }
header { border-bottom: 1px solid var(--line); margin-bottom: 1.5rem; }
header p { color: var(--muted); margin-top: 0; }
h1, h2, h3 { line-height: 1.25; }
h2 { border-bottom: 1px solid var(--line); padding-bottom: .3rem; margin-top: 2rem; }
code { background: var(--soft); border-radius: 4px; padding: .1em .35em; font-size: .9em; }
pre { background: var(--soft); border-radius: 8px; padding: .8rem 1rem; overflow-x: auto; }
pre code { background: none; padding: 0; }
table { border-collapse: collapse; width: 100%; margin: 1rem 0; }
th, td { border: 1px solid var(--line); padding: .45rem .6rem; text-align: left; vertical-align: top; }
th { background: var(--soft); }
blockquote { border-left: 3px solid var(--line); margin-left: 0; padding-left: 1rem; color: var(--muted); }
a.shot { display: inline-block; margin: .4rem .5rem .4rem 0; vertical-align: top; }
a.shot img { max-width: 260px; max-height: 520px; border: 1px solid var(--line); border-radius: 10px; }
a.shot span { display: block; font-size: .8em; color: var(--muted); }
.gallery { display: flex; flex-wrap: wrap; }
"""


def render(markdown: str, *, title: str, subtitle: str, shots_folder: str, shots: list, language: str | None) -> str:
    """The page of `markdown`. `shots` are the file names in `shots_folder`, a path relative to the page."""
    available = {name.lower(): name for name in shots}
    cited: set = set()

    def shot(name: str) -> str:
        real = available[name.lower()]
        cited.add(real)
        source = html.escape("%s/%s" % (shots_folder, real), quote=True)
        label = html.escape(real)
        return '<a class="shot" href="%s" target="_blank"><img src="%s" alt="%s" loading="lazy"><span>%s</span></a>' % (
            source, source, label, label)

    def shots_in(text: str) -> str:
        """Escaped `text`, each screenshot it names shown in place."""
        out, last = [], 0
        for match in SHOT_PATTERN.finditer(text):
            if match.group(1).lower() not in available:
                continue
            out.append(html.escape(text[last:match.start()], quote=False))
            out.append(shot(match.group(1)))
            last = match.end()
        out.append(html.escape(text[last:], quote=False))
        return "".join(out)

    def inline(text: str) -> str:
        parts = re.split(r"(`[^`]+`)", text)
        out = []
        for part in parts:
            if len(part) > 1 and part.startswith("`") and part.endswith("`"):
                code = part[1:-1]
                match = SHOT_PATTERN.fullmatch(code.strip())
                if match and match.group(1).lower() in available:
                    out.append(shot(match.group(1)))
                else:
                    out.append("<code>%s</code>" % html.escape(code, quote=False))
                continue
            rendered = shots_in(part)
            rendered = _LINK.sub(lambda m: '<a href="%s">%s</a>' % (html.escape(html.unescape(m.group(2)), quote=True), m.group(1)), rendered)
            rendered = _BOLD.sub(r"<strong>\1</strong>", rendered)
            out.append(rendered)
        return "".join(out)

    body = _blocks(markdown.splitlines(), inline)
    uncited = [name for name in shots if name not in cited]
    if uncited:
        body.append("<h2>Screenshots</h2>")
        body.append('<div class="gallery">%s</div>' % "".join(shot(name) for name in uncited))
    lang = ' lang="%s"' % html.escape(language, quote=True) if language else ""
    return (
        "<!doctype html>\n<html%s>\n<head>\n<meta charset=\"utf-8\">\n"
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
        "<title>%s</title>\n<style>%s</style>\n</head>\n<body>\n"
        "<header><h1>%s</h1><p>%s</p></header>\n%s\n</body>\n</html>\n"
    ) % (lang, html.escape(title), STYLE, html.escape(title), html.escape(subtitle), "\n".join(body))


def _blocks(lines: list, inline) -> list:
    out: list = []
    paragraph: list = []
    index = 0

    def flush():
        if paragraph:
            out.append("<p>%s</p>" % "<br>\n".join(inline(line.strip()) for line in paragraph))
            paragraph.clear()

    while index < len(lines):
        line = lines[index]
        stripped = line.strip()
        if not stripped:
            flush()
            index += 1
        elif stripped.startswith("```"):
            flush()
            code = []
            index += 1
            while index < len(lines) and not lines[index].strip().startswith("```"):
                code.append(lines[index])
                index += 1
            index += 1
            out.append("<pre><code>%s</code></pre>" % html.escape("\n".join(code), quote=False))
        elif re.match(r"^#{1,6}\s", stripped):
            flush()
            level = len(stripped) - len(stripped.lstrip("#"))
            # The page title is the h1: the report's headings start at h2.
            level = min(level + 1, 6)
            out.append("<h%d>%s</h%d>" % (level, inline(stripped.lstrip("#").strip()), level))
            index += 1
        elif re.fullmatch(r"(-{3,}|\*{3,}|_{3,})", stripped):
            flush()
            out.append("<hr>")
            index += 1
        elif stripped.startswith("|") and index + 1 < len(lines) and _TABLE_SEPARATOR.match(lines[index + 1]):
            flush()
            rows = [stripped]
            index += 2
            while index < len(lines) and lines[index].strip().startswith("|"):
                rows.append(lines[index].strip())
                index += 1
            out.append(_table(rows, inline))
        elif stripped.startswith(">"):
            flush()
            quote = []
            while index < len(lines) and lines[index].strip().startswith(">"):
                quote.append(lines[index].strip()[1:].lstrip())
                index += 1
            out.append("<blockquote>%s</blockquote>" % "\n".join(_blocks(quote, inline)))
        elif _LIST_ITEM.match(line):
            flush()
            items = []
            while index < len(lines):
                current = lines[index]
                match = _LIST_ITEM.match(current)
                if match:
                    items.append([len(match.group(1).expandtabs(4)), match.group(2)[0].isdigit(), match.group(3)])
                elif current.strip() and current.startswith((" ", "\t")) and items:
                    items[-1][2] += " " + current.strip()
                else:
                    break
                index += 1
            out.append(_list(items, inline))
        else:
            paragraph.append(line)
            index += 1
    flush()
    return out


def _cells(row: str) -> list:
    row = row.strip()
    if row.startswith("|"):
        row = row[1:]
    if row.endswith("|"):
        row = row[:-1]
    return [cell.strip() for cell in row.split("|")]


def _table(rows: list, inline) -> str:
    head = "".join("<th>%s</th>" % inline(cell) for cell in _cells(rows[0]))
    body = "".join("<tr>%s</tr>" % "".join("<td>%s</td>" % inline(cell) for cell in _cells(row)) for row in rows[1:])
    return "<table><thead><tr>%s</tr></thead><tbody>%s</tbody></table>" % (head, body)


def _list(items: list, inline) -> str:
    """Nested lists from (indent, ordered, text), a deeper indent opening a list inside the last item."""
    out: list = []
    stack: list = []  # (indent, tag)
    for indent, ordered, text in items:
        tag = "ol" if ordered else "ul"
        while stack and indent < stack[-1][0]:
            out.append("</li></%s>" % stack.pop()[1])
        if stack and indent == stack[-1][0]:
            out.append("</li>")
        elif not stack or indent > stack[-1][0]:
            out.append("<%s>" % tag)
            stack.append((indent, tag))
        out.append("<li>%s" % inline(text))
    while stack:
        out.append("</li></%s>" % stack.pop()[1])
    return "".join(out)
