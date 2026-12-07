#!/usr/bin/env python3
"""Structural lint for the hand-maintained ScreenLight.xcodeproj (no Xcode needed).

Checks: every object id referenced is defined exactly once; every synchronized folder and
referenced Info.plist exists; every target's deployment target is inherited from the project
(single iOS floor, DECISIONS D-01). Proves structure only — not that Xcode will build it.
Run: python3 -I scripts/lint-project.py
"""
import os
import re
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
path = os.path.join(root, "ScreenLight.xcodeproj", "project.pbxproj")
text = open(path, encoding="utf-8").read()
errors = []

defs = re.findall(r"^\t\t([0-9A-F]{24}) .*?= \{", text, re.M)
refs = set(re.findall(r"\b([0-9A-F]{24})\b", text))
dups = sorted({d for d in defs if defs.count(d) > 1})
undefined = sorted(refs - set(defs))
if dups:
    errors.append(f"duplicate object ids: {dups}")
if undefined:
    errors.append(f"referenced but undefined ids: {undefined}")

for folder in re.findall(r"isa = PBXFileSystemSynchronizedRootGroup;\s*path = ([^;]+);", text):
    if not os.path.isdir(os.path.join(root, folder.strip('"'))):
        errors.append(f"synchronized folder missing: {folder}")

for plist in set(re.findall(r'(?<![A-Z_])INFOPLIST_FILE = "?([^";]+)"?;', text)):
    if not os.path.isfile(os.path.join(root, plist)):
        errors.append(f"Info.plist missing: {plist}")

# Deployment target only at project level (2 = Debug + Release of the project).
if len(re.findall(r"IPHONEOS_DEPLOYMENT_TARGET = ", text)) != 2:
    errors.append("IPHONEOS_DEPLOYMENT_TARGET must be set only at project level")

if errors:
    print("FAIL project lint:\n  " + "\n  ".join(errors))
    sys.exit(1)
print(f"project lint OK ({len(defs)} objects)")
