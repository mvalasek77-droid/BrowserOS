#!/usr/bin/env python3
"""Render the bundled legal Markdown into the hosted HTML pages.

The App Store listing must link to a public Privacy Policy (and we link Terms
too). Generating the HTML from the same Markdown the app bundles guarantees
the two never drift. Run after editing App/Resources/*.md:

    python3 Scripts/build_legal_pages.py
"""
import html
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT.parent / "docs" / "leonida-guide"
DOCS = {
    "TermsOfUse.md": ("terms-of-use.html", "Terms of Use"),
    "PrivacyPolicy.md": ("privacy-policy.html", "Privacy Policy"),
}

STYLE = """
:root { color-scheme: light dark; --accent: #EC487A; }
body { font: 17px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
       max-width: 720px; margin: 0 auto; padding: 48px 24px 80px; }
h1 { font-size: 34px; letter-spacing: -0.02em; margin-bottom: 4px; }
h2 { font-size: 20px; margin-top: 32px; }
a { color: var(--accent); }
nav { margin-bottom: 32px; font-size: 15px; }
nav a { margin-right: 16px; text-decoration: none; font-weight: 600; }
footer { margin-top: 48px; font-size: 13px; opacity: 0.7; }
"""

NAV = '<nav><a href="index.html">Support</a><a href="terms-of-use.html">Terms of Use</a><a href="privacy-policy.html">Privacy Policy</a></nav>'
FOOTER = "<footer>Leonida Field Guide is an unofficial fan guide and is not affiliated with Rockstar Games or Take-Two Interactive.</footer>"


def inline(text: str) -> str:
    text = html.escape(text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"\*(.+?)\*", r"<em>\1</em>", text)
    return text


def render(md: str) -> str:
    out, para, in_list = [], [], False

    def flush():
        nonlocal in_list
        if para:
            out.append(f"<p>{inline(' '.join(para))}</p>")
            para.clear()
        if in_list:
            out.append("</ul>")
            in_list = False

    for raw in md.splitlines():
        line = raw.strip()
        if not line:
            flush()
        elif line.startswith("## "):
            flush(); out.append(f"<h2>{inline(line[3:])}</h2>")
        elif line.startswith("# "):
            flush(); out.append(f"<h1>{inline(line[2:])}</h1>")
        elif line.startswith("- "):
            if para:
                out.append(f"<p>{inline(' '.join(para))}</p>"); para.clear()
            if not in_list:
                out.append("<ul>"); in_list = True
            out.append(f"<li>{inline(line[2:])}</li>")
        else:
            para.append(line)
    flush()
    return "\n".join(out)


def page(title: str, body: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)} — Leonida Field Guide</title>
<style>{STYLE}</style>
</head>
<body>
{NAV}
{body}
{FOOTER}
</body>
</html>
"""


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for src, (dest, title) in DOCS.items():
        md = (ROOT / "App" / "Resources" / src).read_text(encoding="utf-8")
        (OUT / dest).write_text(page(title, render(md)), encoding="utf-8")
        print(f"wrote {OUT / dest}")

    support = """<h1>Leonida Field Guide — Support</h1>
<p>An unofficial, source-linked guide to Lucia Caminos and the world of Leonida.</p>
<h2>Restoring your purchase</h2>
<p>Open <strong>Settings › Restore Purchase</strong> in the app while signed in to the Apple Account you bought the Full Guide with.</p>
<h2>Refunds</h2>
<p>Purchases are processed by Apple. Request a refund at <a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>.</p>
<h2>Corrections</h2>
<p>Spotted an outdated or wrong tip? Every tip links to its sources and carries a confidence label. Please report corrections through this repository's issue tracker.</p>
"""
    (OUT / "index.html").write_text(page("Support", support), encoding="utf-8")
    print(f"wrote {OUT / 'index.html'}")


if __name__ == "__main__":
    main()
