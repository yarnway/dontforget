#!/usr/bin/env python3
"""List Windows skip declarations. A parameterized declaration may skip multiple cases."""

import argparse
import re
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
TEST_DIR = ROOT_DIR / "test"


def scan_windows_skipped_tests() -> list[dict]:
    skipped = []
    if not TEST_DIR.is_dir():
        raise FileNotFoundError(TEST_DIR)

    declarations = re.compile(
        r"""^\s*(?:test(?:Widgets)?\(\s*['"](?P<name>[^'"]+)['"]"""
        r"""|skip:\s*(?P<condition>Platform\.isWindows|!Platform\.isMacOS)\b"""
        r"""(?:\s*\?\s*['"](?P<reason>[^'"]+)['"]\s*:\s*false)?\s*[,)])""",
        re.MULTILINE,
    )
    for path in sorted(TEST_DIR.rglob("*_test.dart")):
        content = path.read_text(encoding="utf-8")
        current_test = "(test block)"
        for match in declarations.finditer(content):
            if match["name"]:
                current_test = match["name"]
                continue
            skipped.append({
                "file": path.relative_to(ROOT_DIR).as_posix(),
                "line": content.count("\n", 0, match.start("condition")) + 1,
                "test": current_test,
                "rationale": match["reason"] or match["condition"],
            })
    return skipped


def runtime_skip_count(log: Path) -> int:
    # Only a complete run gives a total. Intermediate progress can be misleading.
    summary = log.read_text(encoding="utf-8-sig").rstrip().splitlines()
    match = re.search(r"\+\d+(?: ~(\d+))?: All tests passed!$", summary[-1] if summary else "")
    if match:
        return int(match[1] or 0)
    raise ValueError("No successful Flutter expanded summary found")


def report(log: Path | None = None) -> int:
    items = scan_windows_skipped_tests()
    print("=" * 104)
    print("                Windows CI Skip Declarations and Reasons")
    print("=" * 104)
    print(f"{'File':<42} {'Line':<6} {'Rationale':<30} {'Test Name'}")
    print("-" * 104)

    for item in items:
        file_display = item["file"]
        if len(file_display) > 40:
            file_display = "..." + file_display[-37:]
        test_display = item["test"]
        if len(test_display) > 24:
            test_display = test_display[:21] + "..."
        print(f"{file_display:<42} {item['line']:<6} {item['rationale'][:28]:<30} {test_display}")

    print("=" * 104)
    print(f"Windows skip declarations: {len(items)}.")
    if log:
        print(f"Skipped cases in Flutter run: {runtime_skip_count(log)}.")
    else:
        print("Parameterized tests may skip multiple cases. Use --log for the runtime count.")
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--log", type=Path, help="Completed Flutter --reporter expanded log")
    sys.exit(report(parser.parse_args().log))
