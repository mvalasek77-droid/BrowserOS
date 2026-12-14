#!/usr/bin/env python3
"""Copy the named screenshots out of an .xcresult bundle.

Usage: export_screenshots.py <result.xcresult> <output dir>

Runs `xcrun xcresulttool export attachments` and renames each file to the attachment's
name (01-scan.png, ...), dropping anything that isn't a named App Store screenshot.
"""
import json, pathlib, re, shutil, subprocess, sys, tempfile

result, out = sys.argv[1], pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
raw = pathlib.Path(tempfile.mkdtemp())
subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result, "--output-path", str(raw)], check=True)

manifest = json.loads((raw / "manifest.json").read_text())
count = 0
for test in manifest:
    for a in test.get("attachments", []):
        m = re.match(r"(\d\d[a-z]?-[A-Za-z0-9-]+)", a.get("suggestedHumanReadableName", ""))
        if not m:
            continue
        src = raw / a["exportedFileName"]
        dst = out / (m.group(1) + src.suffix)
        shutil.copy(src, dst)
        count += 1
        print(dst.name)
print(f"{count} screenshots in {out}")
if count == 0:
    sys.exit("no screenshots found in the result bundle")
