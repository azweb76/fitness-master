#!/usr/bin/env python3
"""Checks App Store field lengths in listing.md."""
import re, sys, pathlib

text = pathlib.Path(__file__).with_name("listing.md").read_text()

def section(title):
    m = re.search(r"## " + re.escape(title) + r"[^\n]*\n\n(.*?)(?=\n## |\Z)", text, re.S)
    return m.group(1).strip() if m else ""

def row(field):
    m = re.search(r"\| " + re.escape(field) + r"[^|]*\| ([^|]+) \|", text)
    return m.group(1).strip() if m else ""

checks = {
    "Name": (row("Name"), 30),
    "Subtitle": (row("Subtitle"), 30),
    "Promotional text": (section("Promotional text"), 170),
    "Keywords": (section("Keywords"), 100),
    "Description": (section("Description"), 4000),
}
ok = True
for name, (value, limit) in checks.items():
    status = "ok" if 0 < len(value) <= limit else "TOO LONG" if value else "MISSING"
    ok &= status == "ok"
    print(f"{name}: {len(value)}/{limit} {status}")
sys.exit(0 if ok else 1)
