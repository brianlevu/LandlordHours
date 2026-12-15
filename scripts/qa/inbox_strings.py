#!/usr/bin/env python3
"""Builds / checks Sources/Resources/Strings/Inbox.xcstrings, and checks Foundations.xcstrings.

Every `String(localized: "key", defaultValue: "…", table: "Inbox")` anywhere under Sources/ is a key
(the Inbox package, the intent replies, and any later file such as the agent connector's).
Interpolations need a format specifier in the catalog (Swift emits %lld for Int, %@ for String);
SPEC maps the Inbox keys that interpolate. `--write` rewrites the Inbox catalog (keeping comments the
code doesn't give); the default checks it.

Foundations (shared components): every `table: "Foundations"` key under Sources/ must be in its
catalog; a plain key's value must equal the code's default, and an interpolating key must have as
many format specifiers as the code has interpolations. Check only, never rewritten.
"""
import json, re, sys, pathlib

root = pathlib.Path(__file__).resolve().parents[2]
sources = root / "Sources"
catalog = root / "Sources/Resources/Strings/Inbox.xcstrings"

SPEC = {
    "inbox.row.title": "%@ at %@",
    "inbox.toast.logged": "Logged %@",
    "inbox.toast.loggedMany": "Logged %lld",
    "inbox.row.confirmHours": "Confirm %@",
    "inbox.batch.confirm": "Confirm %lld likely",
    "inbox.backfill.title": "%lld from your last 90 days",
    "backfill.events.progress": "%lld of %lld events",
    "backfill.found.line": "%lld found so far",
    "backfill.scanning.a11y": "Looking through your calendar. %@",
    "confirm.mute.named": "Events named “%@”",
    "confirm.subtitle": "%@ · %@",
    "confirm.schedule": "Your calendar had this from %@ to %@. Change it if the work ran long or short.",
    "confirm.log.hours": "Log %@",
    "confirm.missing": "Add %@ to log this.",
    "confirm.missing.andPerson": "%@ %@",
    "inbox.row.meta": "%@\u00a0·\u00a0%@",
    "inbox.row.from": "From %@",
    "confirm.from": "From %@ · %@",
    "confirm.sharedFrom": "Shared from another app · %@",
    # Siri and Shortcuts replies (LandlordHoursAppIntents.swift). Numbers are passed as text, so %@.
    "intent.summary.pastGoal": "You have %@ hours for %@, past your %@-hour goal.",
    "intent.summary.progress": "You have %@ of your %@ hours for %@.",
    "intent.summary.behind.one": "You’re %@ hour behind pace",
    "intent.summary.behind.other": "You’re %@ hours behind pace",
    "intent.waiting.other": "%@ visits are waiting for you to confirm",
    "intent.join.sentences": "%@ %@",
    "intent.join.paceAndWaiting": "%@, and %@.",
    "intent.join.period": "%@.",
    "intent.next.recommendation": "%@. %@",
}

def pattern(table):
    return re.compile(r'String\(localized:\s*"([^"]+)",\s*defaultValue:\s*"((?:[^"\\]|\\.|\\\([^)]*\))*)",\s*table:\s*"' + table + r'"(?:,\s*comment:\s*"((?:[^"\\]|\\.)*)")?')

pat = pattern("Inbox")
swift_files = sorted(sources.rglob("*.swift"))
found = {}
for f in swift_files:
    for m in pat.finditer(f.read_text()):
        key, default, comment = m.group(1), m.group(2), m.group(3)
        default = default.replace('\\u{201C}', '“').replace('\\u{201D}', '”')
        if "\\(" in default:
            if key not in SPEC:
                sys.exit(f"{f.name}: {key} interpolates but has no SPEC entry")
            n = default.count("\\(")
            if SPEC[key].count("%") != n:
                sys.exit(f"{key}: {n} interpolations vs {SPEC[key]}")
            value = SPEC[key]
        else:
            value = default
        if key in found and found[key][0] != value:
            sys.exit(f"{key}: two different values {found[key][0]!r} / {value!r}")
        found[key] = (value, comment)

def entry(value, comment):
    e = {"extractionState": "manual", "localizations": {"en": {"stringUnit": {"state": "translated", "value": value}}}}
    if comment:
        e["comment"] = comment
    return e

def unescape(text):
    return re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda m: chr(int(m.group(1), 16)), text).replace('\\"', '"')

def check_foundations():
    """Problems in Foundations.xcstrings against the code (empty when it matches)."""
    cat = json.loads((root / "Sources/Resources/Strings/Foundations.xcstrings").read_text())["strings"]
    seen, problems = {}, []
    fpat = pattern("Foundations")
    for f in swift_files:
        for m in fpat.finditer(f.read_text()):
            key, default = m.group(1), unescape(m.group(2))
            seen[key] = f.name
            if key not in cat:
                problems.append(f"Foundations: {key} ({f.name}) is not in the catalog")
                continue
            value = cat[key]["localizations"]["en"]["stringUnit"]["value"]
            n = default.count("\\(")
            if n:
                if len(re.findall(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\df)", value)) != n:
                    problems.append(f"Foundations: {key}: {n} interpolations vs {value!r}")
            elif value != default:
                problems.append(f"Foundations: {key}: catalog {value!r} vs code {default!r}")
    return len(seen), problems

have_inbox = json.loads(catalog.read_text()) if catalog.exists() else {"strings": {}}
found = {k: (v, c or have_inbox["strings"].get(k, {}).get("comment")) for k, (v, c) in found.items()}
want = {"sourceLanguage": "en", "strings": {k: entry(*found[k]) for k in sorted(found)}, "version": "1.0"}
f_count, f_problems = check_foundations()
for line in f_problems:
    print(line)
print(f"Foundations: {f_count} keys checked, {len(f_problems)} problems")
if "--write" in sys.argv:
    catalog.write_text(json.dumps(want, indent=2, ensure_ascii=False) + "\n")
    print(f"wrote {len(found)} keys")
else:
    have = have_inbox
    missing = sorted(set(found) - set(have["strings"]))
    extra = sorted(set(have["strings"]) - set(found))
    wrong = [k for k in found if k in have["strings"] and have["strings"][k]["localizations"]["en"]["stringUnit"]["value"] != found[k][0]]
    print(f"{len(found)} keys; missing {missing}; extra {extra}; wrong {wrong}")
    sys.exit(1 if (missing or extra or wrong or f_problems) else 0)
