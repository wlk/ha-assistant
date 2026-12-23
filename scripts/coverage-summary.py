"""Prints line coverage per file from the JSON that `swift test --enable-code-coverage` writes.

Usage: coverage-summary.py <codecov.json> <minimum percent>
"""

import json
import sys

APP_CODE = "/Sources/HAAssistant"


def main(path: str, minimum: float) -> int:
    with open(path, encoding="utf-8") as file:
        files = json.load(file)["data"][0]["files"]
    lines = {
        entry["filename"].split("/Sources/")[1]: entry["summary"]["lines"]
        for entry in files
        if APP_CODE in entry["filename"]
    }
    for name, counts in sorted(lines.items(), key=lambda item: item[1]["percent"]):
        print(f"{counts['percent']:6.1f} %  {name}")

    covered = sum(counts["covered"] for counts in lines.values())
    total = sum(counts["count"] for counts in lines.values())
    percent = 100 * covered / total
    print(f"{percent:6.1f} %  total ({covered} of {total} lines, minimum {minimum:g} %)")
    return 0 if percent >= minimum else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], float(sys.argv[2])))
