#!/usr/bin/env python3
"""Regenerate USER_GUIDE.md from the in-app guide (AIShield/Views/GuideContent.swift).

The app is the source of truth; run this after editing the guide:
    python3 scripts/generate_user_guide.py
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "AIShield" / "Views" / "GuideContent.swift"
OUT = ROOT / "USER_GUIDE.md"

STR = r'"((?:[^"\\]|\\.)*)"'

PLAN_TABLE = """| Feature | Free | Ultra | Max |
|---|:-:|:-:|:-:|
""" + "\n".join(
    f"| {name} | {'✓' if t == 0 else '–'} | {'✓' if t <= 1 else '–'} | ✓ |"
    for name, t in [
        ("9 attack tests: interception, DNS, DNS watch, redirection, injection, device", 0),
        ("Scan summary: what was checked & what to do", 0),
        ("Automatic rescans & alerts", 0),
        ("AI investigations with Apple Intelligence", 0),
        ("AI thinks like an attacker: 3 likeliest attack paths", 0),
        ("Test: Full banking sweep (all 20 sites every scan)", 1),
        ("Test: DNS Deep Dive", 1),
        ("Test: Password breach check", 1),
        ("Claude, ChatGPT, Gemini, Grok or Apex AI investigators", 1),
        ("Live web search for known scams (Claude)", 1),
        ("Deep hunt: 6+ attack paths & attacker's next moves", 1),
        ("Test: Watched sites (up to 10 of your own)", 2),
        ("Test: Full audit", 2),
        ("Claude Fable, obsessively rigorous mode", 2),
        ("Exhaustive hunt: full attack chain & evasion tricks", 2),
        ("Auto-investigate detected attacks", 2),
        ("Per-investigation spending cap & live cost", 2),
    ]
)


def unescape(s: str) -> str:
    return s.replace('\\"', '"').replace("\\\\", "\\")


def strings(s: str):
    return [unescape(m) for m in re.findall(STR, s)]


def main() -> None:
    src = SRC.read_text()
    body = src[src.index("static let chapters"):]
    chunks = body.split("GuideChapter(")[1:]
    out = ["# AI Threat Scan User Guide", "",
           "_The same guide is in the app under **Settings › How AI Threat Scan Works**._", ""]
    for n, chunk in enumerate(chunks, 1):
        title = re.search(r'title:\s*' + STR, chunk).group(1)
        summary = re.search(r'summary:\s*' + STR, chunk).group(1)
        minutes = re.search(r'minutes:\s*(\d+)', chunk).group(1)
        out += [f"## {n}. {unescape(title)}", f"*{unescape(summary)} ({minutes} min)*", ""]
        blocks = chunk[chunk.index("blocks:"):]
        for m in re.finditer(r'\.(text|heading|tip|warning|term|steps|bullets|planComparison|action)\b'
                             r'(\((?:[^()"]|' + STR + r'|\([^()]*\))*\))?', blocks):
            kind, args = m.group(1), m.group(2) or ""
            vals = strings(args)
            if kind == "text":
                out += [vals[0], ""]
            elif kind == "heading":
                out += [f"### {vals[0]}", ""]
            elif kind == "tip":
                out += [f"> 💡 **Tip:** {vals[0]}", ""]
            elif kind == "warning":
                out += [f"> ⚠️ **Important:** {vals[0]}", ""]
            elif kind == "term":
                out += [f"**{vals[0]}**  ", vals[1], ""]
            elif kind == "steps":
                out += [f"{i}. {v}" for i, v in enumerate(vals, 1)] + [""]
            elif kind == "bullets":
                out += [f"- {v}" for v in vals] + [""]
            elif kind == "planComparison":
                out += [PLAN_TABLE, ""]
        out.append("")
    OUT.write_text("\n".join(out).rstrip() + "\n")
    print(f"Wrote {OUT.relative_to(ROOT)} ({len(chunks)} chapters)")


if __name__ == "__main__":
    main()
