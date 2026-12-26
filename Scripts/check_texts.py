#!/usr/bin/env python3
"""Checks the translations: every language has every text, placeholders match, no broken escapes,
every key used in the code exists and none is left over, no fixed texts in the views. Exit code 1 on findings."""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
bad = []
tables = {}
for path in sorted(root.glob("Resources/*.lproj/Localizable.strings")):
    lang = path.parent.stem
    text = path.read_text(encoding="utf-8")
    pairs = re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";', text, re.M)
    tables[lang] = dict(pairs)
    keys = [k for k, _ in pairs]
    bad += [f"{lang}: twice: {k}" for k in sorted({k for k in keys if keys.count(k) > 1})]
    for key, value in pairs:
        # \u00DF is not an escape in .strings files (that is \U00df), it shows up as "u00DF"
        if re.search(r"\\u[0-9a-fA-F]{4}", value):
            bad.append(f"{lang}: broken escape in {key}")
        if "\u2014" in value or "\u2013" in value:
            bad.append(f"{lang}: long dash in {key}")

base = tables["en"]
for lang, table in tables.items():
    bad += [f"{lang}: missing: {k}" for k in base.keys() - table.keys()]
    bad += [f"{lang}: not in English: {k}" for k in table.keys() - base.keys()]
    bad += [f"{lang}: placeholders differ: {k}" for k in base.keys() & table.keys()
            if re.findall(r"%[@d]", base[k]) != re.findall(r"%[@d]", table[k])]

prefixes = "|".join(sorted({k.split(".")[0] for k in base if "." in k}))
names = set()
everywhere = set()
for path in sorted(root.glob("Sources/*.swift")):
    code = re.sub(r"(^|\s)//.*", "", path.read_text(encoding="utf-8"), flags=re.M)
    used = set(re.findall(r'L\("([^"\\]+)"\)', code)) | set(re.findall(rf'"((?:{prefixes})\.[A-Za-z]+)"', code))
    bad += [f"{path.name}: unknown key: {k}" for k in sorted(used - base.keys())]
    everywhere |= used
    fixed = re.findall(r'\b(?:Text|Button|Toggle|Link|\.alert)\("([^"\\]*[A-Za-z]{2}[^"\\]*)"', code)
    bad += [f"{path.name}: fixed text: {t}" for t in fixed if t not in names]

dynamic = {f"page.{p}" for p in ("general", "player", "keys", "access", "about")}
bad += [f"not used: {k}" for k in sorted(base.keys() - everywhere - dynamic)]

print(f"{len(base)} texts in {len(tables)} languages, {len(bad)} findings")
print("\n".join(bad))
sys.exit(1 if bad else 0)
