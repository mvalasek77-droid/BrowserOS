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

    # Guidebook structure: every category sits in exactly one part, and the
    # category array is in book order (the app numbers chapters from it).
    parts = data.get("parts", [])
    if not parts:
        err("missing parts (table of contents)")
    flat: list[str] = []
    for part in parts:
        for k in ("id", "numeral", "title", "subtitle", "categories"):
            if not part.get(k):
                err(f"part {part.get('id')} missing {k}")
        flat.extend(part.get("categories", []))
    if sorted(flat) != sorted(cat_ids) or len(flat) != len(set(flat)):
        err("every category must appear in exactly one part")
    elif flat != cat_ids:
        err("categories array must follow part order")

    checklists = data.get("checklists", [])
    seen_cl: set[str] = set()
    seen_items: set[str] = set()
    for cl in checklists:
        cid = cl.get("id", "<no id>")
        if not ID_RE.match(cid) or cid in seen_cl:
            err(f"checklist id invalid or duplicate: {cid}")
        seen_cl.add(cid)
        for k in ("title", "subtitle", "symbol", "tint", "items"):
            if not cl.get(k):
                err(f"checklist {cid} missing {k}")
        if cl.get("tint") not in TINTS:
            err(f"checklist {cid} has unknown tint {cl.get('tint')}")
        for item in cl.get("items", []):
            iid = item.get("id", "")
            if not ID_RE.match(iid) or iid in seen_items:
                err(f"checklist item id invalid or duplicate: {iid}")
            seen_items.add(iid)
            if not item.get("text", "").strip():
                err(f"checklist item {iid} has no text")
            if "tip" in item and item["tip"] not in tip_ids:
                err(f"checklist item {iid} links to unknown tip {item['tip']}")
        if BANNED.search(json.dumps(cl)):
            err(f"checklist {cid} contains content outside App Store guideline 1.1")
    if checklists and not any(cl.get("isFree") for cl in checklists):
        err("at least one checklist must be free")

    # Map: schematic areas on a unit square, pins linked to real tips.
    gmap = data.get("map")
    map_pins = 0
    if gmap is not None:
        KINDS = {"weapon", "vehicle", "collectible", "secret", "radio", "shop", "story"}
        area_ids: set[str] = set()
        for a in gmap.get("areas", []):
            aid = a.get("id", "<no id>")
            if aid in area_ids:
                err(f"map area duplicate: {aid}")
            area_ids.add(aid)
            if not a.get("name"):
                err(f"map area {aid} has no name")
            if a.get("tint") not in TINTS:
                err(f"map area {aid} has unknown tint {a.get('tint')}")
            for k in ("x", "y", "spreadX", "spreadY"):
                if not isinstance(a.get(k), (int, float)):
                    err(f"map area {aid} missing number {k}")
            if all(isinstance(a.get(k), (int, float)) for k in ("x", "y", "spreadX", "spreadY")):
                if not (0 <= a["x"] - a["spreadX"] and a["x"] + a["spreadX"] <= 1
                        and 0 <= a["y"] - a["spreadY"] and a["y"] + a["spreadY"] <= 1):
                    err(f"map area {aid} spills outside the map")
        pin_ids: set[str] = set()
        for pin in gmap.get("pins", []):
            pid = pin.get("id", "<no id>")
            if not ID_RE.match(pid) or pid in pin_ids:
                err(f"map pin id invalid or duplicate: {pid}")
            pin_ids.add(pid)
            if pin.get("kind") not in KINDS:
                err(f"map pin {pid} has unknown kind {pin.get('kind')}")
            if pin.get("area") is not None and pin.get("area") not in area_ids:
                err(f"map pin {pid} in unknown area {pin.get('area')}")
            if pin.get("tip") not in tip_ids:
                err(f"map pin {pid} links to unknown tip {pin.get('tip')}")
            if not pin.get("title", "").strip() or not pin.get("place", "").strip():
                err(f"map pin {pid} needs a title and a place")
            if BANNED.search(json.dumps(pin)):
                err(f"map pin {pid} contains content outside App Store guideline 1.1")
            if ("x" in pin) != ("y" in pin):
                err(f"map pin {pid} needs both x and y, or neither")
            if "x" in pin and not (0 <= pin["x"] <= 1 and 0 <= pin["y"] <= 1):
                err(f"map pin {pid} is off the map")
        for a in gmap.get("areas", []):
            if "zoom" in a and not (1 < a["zoom"] <= 10):   # MapView.maxZoom
                err(f"map area {a.get('id')} zoom must be in (1, 10]")
        for lab in gmap.get("labels", []):
            if not lab.get("name") or not (0 <= lab.get("x", -1) <= 1 and 0 <= lab.get("y", -1) <= 1):
                err(f"map label {lab.get('name')} needs a name and an on-map position")
        if not (ROOT / "App" / "Assets.xcassets" / "LeonidaMap.imageset" / "LeonidaMap.jpg").exists():
            err("map artwork missing: run Scripts/render_map.py")
        tiles = ROOT / "App" / "Resources" / "MapTiles"
        missing = [f"r{r}-c{c}" for r in range(10) for c in range(8)
                   if not (tiles / f"LeonidaMap-r{r}-c{c}.jpg").exists()]   # MapTiles rows x columns
        if missing:
            err(f"map tiles missing ({len(missing)}): run Scripts/render_map.py")
        if not gmap.get("note", "").strip():
            err("map needs a note saying it is schematic")
        map_pins = len(pin_ids)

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

    # The in-app consent version must match the documents' effective date, so
    # a doc update can't ship without re-prompting users (or vice versa).
    from datetime import datetime
    swift = (ROOT / "App" / "Views" / "LegalDocumentView.swift").read_text(encoding="utf-8")
    m = re.search(r'legalVersion\s*=\s*"(\d{4}-\d{2}-\d{2})"', swift)
    if not m:
        err("AppInfo.legalVersion not found in LegalDocumentView.swift")
    else:
        for doc in ("TermsOfUse.md", "PrivacyPolicy.md"):
            text = (ROOT / "App" / "Resources" / doc).read_text(encoding="utf-8")
            eff = re.search(r"Effective ([A-Z][a-z]+ \d{1,2}, \d{4})", text)
            if not eff:
                err(f"{doc} effective date unreadable")
            elif datetime.strptime(eff.group(1), "%B %d, %Y").strftime("%Y-%m-%d") != m.group(1):
                err(f"{doc} effective date {eff.group(1)} != AppInfo.legalVersion {m.group(1)}")

    total = len(data["tips"])
    free = sum(1 for t in data["tips"] if t.get("isFree"))
    if errors:
        print("FAIL")
        print("\n".join(f"  - {e}" for e in errors))
        return 1
    items = sum(len(cl.get("items", [])) for cl in checklists)
    print(f"OK  {total} tips · {free} free · {len(parts)} parts · {len(cat_ids)} chapters · "
          f"{len(checklists)} checklists ({items} items) · {map_pins} map pins · {len(sources)} sources")
    return 0


if __name__ == "__main__":
    sys.exit(main())
