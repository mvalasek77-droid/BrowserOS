#!/usr/bin/env python3
"""Validate App/Resources/guide.json against the schema the app decodes.

Mirrors the rules in Tests/GuideContentTests.swift so content edits can be
checked on any machine (CI, Linux) without Xcode. Exit code 1 on failure.
"""
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent
GUIDE = ROOT / "App" / "Resources" / "guide.json"

CONFIDENCE = {"official", "confirmed", "reported", "theory"}
TINTS = {"pink", "orange", "teal", "red", "green", "purple", "yellow", "blue", "mint", "indigo", "cyan", "brown"}
ID_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
# Content must stay within App Store guideline 1.1 — guard against regressions.
BANNED = re.compile(r"\b(nud(e|ity)|naked|nsfw|topless|porn)\b", re.I)


def main() -> int:
    errors: list[str] = []
    data = json.loads(GUIDE.read_text(encoding="utf-8"))

    def err(msg: str) -> None:
        errors.append(msg)

    for key in ("schemaVersion", "contentVersion", "updated", "sources", "categories", "tips"):
        if key not in data:
            err(f"missing top-level key: {key}")
    if errors:
        print("\n".join(errors))
        return 1

    sources = data["sources"]
    for sid, src in sources.items():
        if not ID_RE.match(sid):
            err(f"source id not kebab/lowercase: {sid}")
        url = urlparse(src.get("url", ""))
        if url.scheme != "https" or not url.netloc:
            err(f"source {sid} must have an https url")
        if not src.get("name"):
            err(f"source {sid} missing name")

    cat_ids = [c["id"] for c in data["categories"]]
    if len(cat_ids) != len(set(cat_ids)):
        err("duplicate category ids")
    for c in data["categories"]:
        for k in ("id", "title", "subtitle", "symbol", "tint"):
            if not c.get(k):
                err(f"category {c.get('id')} missing {k}")
        if c.get("tint") not in TINTS:
            err(f"category {c['id']} has unknown tint {c.get('tint')}")

    tip_ids: set[str] = set()
    used_sources: set[str] = set()
    free_per_cat: dict[str, int] = {cid: 0 for cid in cat_ids}
    count_per_cat: dict[str, int] = {cid: 0 for cid in cat_ids}

    for t in data["tips"]:
        tid = t.get("id", "<no id>")
        if not ID_RE.match(tid):
            err(f"tip id invalid: {tid}")
        if tid in tip_ids:
            err(f"duplicate tip id: {tid}")
        tip_ids.add(tid)
        for k in ("title", "summary", "body", "confidence", "isFree", "spoiler", "sources", "category"):
            if k not in t:
                err(f"tip {tid} missing {k}")
        if t.get("category") not in free_per_cat:
            err(f"tip {tid} references unknown category {t.get('category')}")
            continue
        count_per_cat[t["category"]] += 1
        if t.get("isFree"):
            free_per_cat[t["category"]] += 1
        if t.get("confidence") not in CONFIDENCE:
            err(f"tip {tid} bad confidence {t.get('confidence')}")
        if not isinstance(t.get("body"), list) or not t["body"] or not all(isinstance(p, str) and p.strip() for p in t["body"]):
            err(f"tip {tid} body must be a non-empty list of paragraphs")
        if not t.get("sources"):
            err(f"tip {tid} needs at least one source")
        for s in t.get("sources", []):
            if s not in sources:
                err(f"tip {tid} references unknown source {s}")
            used_sources.add(s)
        if t.get("confidence") == "official" and "rockstar" not in t.get("sources", []):
            err(f"tip {tid} marked official but does not cite the rockstar source")
        if len(t.get("title", "")) > 60:
            err(f"tip {tid} title too long for a card ({len(t['title'])} > 60)")
        if "input" in t:
            for k in ("playstation", "xbox"):
                if not t["input"].get(k):
                    err(f"tip {tid} input missing {k}")
        blob = json.dumps(t)
        if BANNED.search(blob):
            err(f"tip {tid} contains content outside App Store guideline 1.1")

    for cid in cat_ids:
        if count_per_cat[cid] == 0:
            err(f"category {cid} has no tips")
        if free_per_cat[cid] < 1:
            err(f"category {cid} has no free preview tip")

    unused = set(sources) - used_sources
    if unused:
        err(f"unused sources: {sorted(unused)}")

    # Legal docs: placeholders must be filled before App Store submission.
    for doc in ("TermsOfUse.md", "PrivacyPolicy.md"):
        text = (ROOT / "App" / "Resources" / doc).read_text(encoding="utf-8")
        if "Effective" not in text:
            err(f"{doc} missing an effective date")
        for ph in sorted(set(re.findall(r"\{\{[A-Z_]+\}\}", text))):
            msg = f"{doc} still contains placeholder {ph}"
            if "--release" in sys.argv:
                err(msg)
            else:
                print(f"WARN {msg} (fill in before submitting; --release makes this fatal)")

    total = len(data["tips"])
    free = sum(1 for t in data["tips"] if t.get("isFree"))
    if errors:
        print("FAIL")
        print("\n".join(f"  - {e}" for e in errors))
        return 1
    print(f"OK  {total} tips · {free} free · {len(cat_ids)} categories · {len(sources)} sources")
    return 0


if __name__ == "__main__":
    sys.exit(main())
