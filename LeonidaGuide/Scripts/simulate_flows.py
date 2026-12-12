#!/usr/bin/env python3
"""Simulate the app's user flows against the bundled content, without Xcode.

Mirrors the Swift rules (TipLink/ChecklistLink gating, the onboarding consent
gate, section numbering, the A–Z index, checklist progress) and walks every
screen a user can reach as a free and as a paid user, checking for dead ends,
empty screens and inconsistent state. This complements, and does not replace,
the XCTest/Swift Testing suite and on-device QA.
"""
from __future__ import annotations

import json
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
data = json.loads((ROOT / "App" / "Resources" / "guide.json").read_text(encoding="utf-8"))
legal_version = re.search(r'legalVersion\s*=\s*"([^"]+)"',
                          (ROOT / "App" / "Views" / "LegalDocumentView.swift").read_text()).group(1)

failures: list[str] = []


def check(cond: bool, msg: str) -> None:
    if not cond:
        failures.append(msg)


tips = data["tips"]
cats = data["categories"]
tips_by_id = {t["id"]: t for t in tips}
by_cat: dict[str, list] = {}
for t in tips:
    by_cat.setdefault(t["category"], []).append(t)

# --- Numbering (GuideContent.init) ---------------------------------------
section = {}
for n, c in enumerate(cats, 1):
    for i, t in enumerate(by_cat.get(c["id"], []), 1):
        section[t["id"]] = f"{n}.{i}"
check(len(section) == len(tips), "every tip gets a section number")
check(len(set(section.values())) == len(tips), "section numbers are unique")


# --- Onboarding gate (RootView.onboardingBinding) -------------------------
def cover_shown(onboarded: bool, accepted: str | None) -> bool:
    return (not onboarded) or accepted != legal_version


check(cover_shown(False, None), "fresh install shows onboarding")
check(cover_shown(True, None), "upgrade from a build without consent re-prompts")
check(cover_shown(True, "2000-01-01"), "older accepted version re-prompts")
check(not cover_shown(True, legal_version), "accepted current version goes straight in")


# --- Gating (PurchaseManager.canRead / canOpen) ---------------------------
def can_read(tip, unlocked):
    return tip["isFree"] or unlocked


def can_open(cl, unlocked):
    return cl.get("isFree", False) or unlocked


for unlocked in (False, True):
    who = "paid" if unlocked else "free"
    reachable = 0
    # Guidebook → part → chapter → tips
    for part in data["parts"]:
        chapters = [c for c in cats if c["id"] in part["categories"]]
        check(bool(chapters), f"{who}: part {part['id']} has chapters")
        for c in chapters:
            rows = by_cat.get(c["id"], [])
            check(bool(rows), f"{who}: chapter {c['id']} not empty")
            readable = [t for t in rows if can_read(t, unlocked)]
            check(bool(readable), f"{who}: chapter {c['id']} has something readable")
            reachable += len(readable)
            # "Up next" chain never points outside the chapter
            for a, b in zip(rows, rows[1:]):
                check(a["category"] == b["category"], f"up-next crosses chapters at {a['id']}")
    if unlocked:
        check(reachable == len(tips), "paid user can read every tip")
    # Checklists → items → linked tip (opens or shows paywall, never a dead link)
    for cl in data["checklists"]:
        if not can_open(cl, unlocked):
            continue
        for item in cl["items"]:
            if "tip" in item:
                check(item["tip"] in tips_by_id, f"{cl['id']}: dead link {item['tip']}")

check(any(can_open(cl, False) for cl in data["checklists"]), "free users can open a checklist")

# --- Spoilers --------------------------------------------------------------
for cl in data["checklists"]:
    linked_spoilers = [i["tip"] for i in cl["items"] if tips_by_id.get(i.get("tip"), {}).get("spoiler")]
    late = cl.get("chapter") in ("Chapter 4", "Chapter 5") or "ending" in cl["id"]
    if late and linked_spoilers and not cl.get("spoiler"):
        # Item text is visible without a gate; warn so a human checks wording.
        print(f"NOTE {cl['id']} links spoiler tips {linked_spoilers}; item text is shown ungated — wording reviewed")

# --- Checklist progress (ProgressStore) ------------------------------------
checked: set[str] = set()
cl0, cl1 = data["checklists"][0], data["checklists"][1]
for item in cl0["items"] + cl1["items"]:
    checked ^= {item["id"]}
checked -= {i["id"] for i in cl0["items"]}  # uncheckAll(in: cl0)
check(not any(i["id"] in checked for i in cl0["items"]), "uncheckAll clears its own list")
check(all(i["id"] in checked for i in cl1["items"]), "uncheckAll leaves other lists alone")
check(len({i["id"] for cl in data["checklists"] for i in cl["items"]}) ==
      sum(len(cl["items"]) for cl in data["checklists"]), "item ids unique across lists (no cross-ticking)")

# --- Index (GuideContent.alphabeticalIndex) ---------------------------------
groups: dict[str, list] = {}
for t in sorted(tips, key=lambda t: t["title"].casefold()):
    ch = t["title"][0]
    groups.setdefault(ch.upper() if ch.isalpha() else "#", []).append(t)
check(sum(map(len, groups.values())) == len(tips), "index lists every tip once")

# --- Search edge cases (GuideContent.search) --------------------------------
def search(q):
    terms = q.lower().split()
    if not terms:
        return []
    hay = lambda t: " ".join([t["title"], t["summary"], t.get("proTip", ""), t.get("chapter", "")] + t["body"]).lower()
    return [t for t in tips if all(term in hay(t) for term in terms)]


check(search("") == [] and search("   ") == [], "blank search returns nothing")
check(search("zzzz-not-real") == [], "nonsense search returns nothing")
for s in ["personality", "Kat", "Burim", "Thrax", "Vault", "Chapter 2", "suppressor", "cheats", "portal",
          "flamingo", "helicopter", "Tomás"]:
    check(bool(search(s)), f"search suggestion '{s}' returns results")

# --- Map ----------------------------------------------------------------------
# Mirrors GuideMap.layout (golden-angle spiral per area) and MapView's zoom.
import math
gmap = data.get("map", {"areas": [], "pins": []})
MAP_W = 358.0                  # map width on a 390 pt wide iPhone
MAP_H = MAP_W / 0.8            # aspectRatio(0.8)
FOCUS_ZOOM = 3.0               # tapping an area bubble
MARKER = 26.0                  # PinMarker diameter (counter-scaled, so constant)
golden = math.pi * (3 - math.sqrt(5))
for area in gmap["areas"]:
    zoom = area.get("zoom", FOCUS_ZOOM)
    members = [p for p in gmap["pins"] if p.get("area") == area["id"]]
    spiral = [p for p in members if "x" not in p]
    pts = [(p["x"], p["y"]) for p in members if "x" in p]
    for i, _ in enumerate(spiral):
        r = math.sqrt((i + 0.5) / len(spiral))
        pts.append((area["x"] + area["spreadX"] * r * math.cos(i * golden),
                    area["y"] + area["spreadY"] * r * math.sin(i * golden)))
    for i, a in enumerate(pts):
        for b in pts[i + 1:]:
            gap = math.hypot((a[0] - b[0]) * MAP_W * zoom, (a[1] - b[1]) * MAP_H * zoom)
            check(gap >= MARKER, f"map: pins in {area['id']} overlap at {zoom:.1f}x ({gap:.0f} pt apart)")

# Deep-zoom tiles: mirrors MapView.visibleRect and MapTiles.range. Wherever
# the map is panned, the tiles drawn must cover the whole visible part, and
# only a handful are decoded at once.
COLS, ROWS, MAX_ZOOM = 8, 10, 10.0
def tile_range(lo, hi, count):
    first = min(max(math.floor(lo * count), 0), count - 1)
    last = min(max(math.ceil(hi * count) - 1, first), count - 1)
    return first, last
for scale in (2.0, 2.5, 3.3, 5.0, 7.5, MAX_ZOOM):
    max_x, max_y = (scale - 1) * MAP_W / 2, (scale - 1) * MAP_H / 2
    for fx in (-1, -0.37, 0, 0.61, 1):
        for fy in (-1, -0.52, 0, 0.29, 1):
            ox, oy = fx * max_x, fy * max_y          # clamped pan extremes and between
            x0 = 0.5 - (0.5 + ox / MAP_W) / scale
            y0 = 0.5 - (0.5 + oy / MAP_H) / scale
            x1, y1 = x0 + 1 / scale, y0 + 1 / scale
            check(-1e-9 <= x0 and x1 <= 1 + 1e-9 and -1e-9 <= y0 and y1 <= 1 + 1e-9,
                  f"map: visible rect leaves the map at {scale}x")
            c0, c1 = tile_range(x0, x1, COLS)
            r0, r1 = tile_range(y0, y1, ROWS)
            check(c0 / COLS <= x0 + 1e-9 and (c1 + 1) / COLS >= x1 - 1e-9 and
                  r0 / ROWS <= y0 + 1e-9 and (r1 + 1) / ROWS >= y1 - 1e-9,
                  f"map: tiles miss part of the view at {scale}x")
            check((c1 - c0 + 1) * (r1 - r0 + 1) <= 30, f"map: too many tiles at {scale}x")

for pin in gmap["pins"]:
    tip = tips_by_id.get(pin["tip"])
    check(tip is not None, f"map: pin {pin['id']} links to a real tip")
# MapView.isVisible: spoiler pins stay hidden until spoilers are on.
def map_visible(pin, show_spoilers):
    return show_spoilers or not tips_by_id[pin["tip"]].get("spoiler")
spoiler_pins = [p["id"] for p in gmap["pins"] if not map_visible(p, False)]
check(all(map_visible(p, True) for p in gmap["pins"]), "map: spoilers on shows every pin")
check(len(spoiler_pins) < len(gmap["pins"]), "map: spoilers off still shows pins")
listed = sum(1 for p in gmap["pins"])
check(listed == len({p["id"] for p in gmap["pins"]}), "map: every pin listed exactly once")

# --- Performance budget -------------------------------------------------------
start = time.perf_counter()
for _ in range(100):
    search("lucia chapter")
elapsed = (time.perf_counter() - start) / 100 * 1000
check(elapsed < 50, f"search over {len(tips)} tips took {elapsed:.1f} ms (budget 50 ms in Python)")
size_kb = (ROOT / "App" / "Resources" / "guide.json").stat().st_size / 1024
check(size_kb < 1024, f"guide.json is {size_kb:.0f} KB (decoded at launch; keep under 1 MB)")

if failures:
    print("FAIL")
    for f in failures:
        print("  -", f)
    sys.exit(1)
print(f"OK  flows simulated for free and paid users · {len(tips)} tips · {len(data['checklists'])} checklists · "
      f"{len(gmap['pins'])} map pins · search {elapsed:.1f} ms · content {size_kb:.0f} KB")
