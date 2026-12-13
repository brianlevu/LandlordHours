#!/usr/bin/env python3
"""Siri / Shortcuts strings: every user-facing App Intent string must resolve in a String Catalog.

  python3 scripts/qa/intent_strings.py <path to LandlordHours.app/Metadata.appintents>

Reads the built `extract.actionsdata` (what Siri and the Shortcuts app see) and checks:
  - titles, descriptions, parameter titles, parameter summaries, place names and short titles
    resolve in Sources/Resources/Localizable.xcstrings (key = the English text);
  - every App Shortcut phrase resolves in Sources/Resources/AppShortcuts.xcstrings and still
    contains ${applicationName};
  - every `String(localized: "intent.*", ... table: "Inbox")` reply in Sources/ resolves in
    Sources/Resources/Strings/Inbox.xcstrings.
Prints each string with the catalog and key it resolves to. Exit 1 if any is unresolved.
"""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parents[2]
res = root / "Sources/Resources"


def load(p):
    return json.loads(p.read_text())["strings"]


def collect(path):
    d = json.loads((pathlib.Path(path) / "extract.actionsdata").read_text())
    items = []  # (kind, key, catalog)
    for name, v in sorted(d["actions"].items()):
        items.append((f"{name} title", v["title"]["key"], "Localizable"))
        if "descriptionMetadata" in v:
            items.append((f"{name} description", v["descriptionMetadata"]["descriptionText"]["key"], "Localizable"))
        summary = v.get("actionConfiguration", {}).get("actionSummary", {}).get("wrapper", {}).get("summaryString")
        if summary:
            items.append((f"{name} summary", summary["formatString"], "Localizable"))
        for p in v.get("parameters", []):
            items.append((f"{name} parameter {p['name']}", p["title"]["key"], "Localizable"))
    for e in d["enums"]:
        items.append((f"{e['identifier']} type name", e["displayTypeName"]["key"], "Localizable"))
        for c in e["cases"]:
            items.append((f"{e['identifier']}.{c['identifier']}", c["displayRepresentation"]["title"]["key"], "Localizable"))
    for i, a in enumerate(d["autoShortcuts"]):
        items.append((f"shortcut {i} short title", a["shortTitle"]["key"], "Localizable"))
        for j, p in enumerate(a["phraseTemplates"]):
            items.append((f"shortcut {i} phrase {j}", p["key"], "AppShortcuts"))
    return items


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    cats = {"Localizable": load(res / "Localizable.xcstrings"), "AppShortcuts": load(res / "AppShortcuts.xcstrings"),
            "Inbox": load(res / "Strings/Inbox.xcstrings")}
    items = collect(sys.argv[1])
    pat = re.compile(r'String\(localized:\s*"(intent\.[^"]+)"')
    for f in sorted((root / "Sources").rglob("*.swift")):
        for m in pat.finditer(f.read_text()):
            items.append((f"{f.name} reply", m.group(1), "Inbox"))
    unresolved = 0
    seen = set()
    for kind, key, cat in items:
        entry = cats[cat].get(key)
        value = entry["localizations"]["en"]["stringUnit"]["value"] if entry else None
        ok = entry is not None and value
        if cat == "AppShortcuts" and "${applicationName}" not in key:
            ok = False
        if cat == "Localizable" and value is not None and value != key:
            ok = False  # same English text as the code
        unresolved += 0 if ok else 1
        if (cat, key, kind) not in seen:
            print(f"{'ok  ' if ok else 'FAIL'} {kind:55} -> {cat}.xcstrings [{key}]")
            seen.add((cat, key, kind))
    print(f"{len(items)} strings, {unresolved} unresolved")
    return 1 if unresolved else 0


sys.exit(main())
