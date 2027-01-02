#!/usr/bin/env python3
"""Check the changelog's Unreleased entries against skills/user-writing: short, one line, issue number.

Usage: scripts/check_changelog.py [changelog]    exits 1 and lists the entries that fail
       scripts/check_changelog.py --self-test
"""
import re
import sys
from pathlib import Path

LIMIT = 160


def problems(text):
    found, inside = [], False
    for number, line in enumerate(text.splitlines(), 1):
        if line.startswith("## "):
            inside = line.strip() == "## Unreleased"
            continue
        if not inside or not line.strip() or line.startswith("#"):
            continue
        if not re.match(r"\s*- ", line):
            found.append((number, "not a one-line entry (wrapped line or loose text)"))
            continue
        if len(line) > LIMIT:
            found.append((number, f"{len(line)} characters, the limit is {LIMIT}"))
        if not re.search(r"\(#\d+(, #\d+)*\)\.?$", line.rstrip()):
            found.append((number, "does not end with its issue number, like (#1234)"))
    return found


def self_test():
    def lines(body):
        return [n for n, _ in problems("# Changelog\n## Unreleased\n" + body + "\n## 1.0\n- old, unchecked\n")]

    assert lines("### Fixes\n\n- Good (#1).\n- Good (#1, #22).") == []
    assert lines("- " + "x" * LIMIT + " (#1).") == [3]
    assert lines("- No number.") == [3]
    assert lines("- Wrapped\n  onto two (#1).") == [3, 4]
    assert problems("## 1.0\n- nothing unreleased\n") == []
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        sys.exit()
    default = Path(__file__).resolve().parent.parent / "CHANGELOG.md"
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else default
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as error:
        print(f"{path}: cannot read the changelog ({error})")
        sys.exit(2)
    bad = problems(text)
    for number, why in bad:
        print(f"{path.name}:{number}: {why}")
    sys.exit(1 if bad else 0)
