"""Lists the mutants that no test noticed. Fails if the score is below the minimum.

Usage: mutation-summary.py <muter report.json> <minimum score>
"""

import json
import sys


def main(path: str, minimum: int) -> int:
    with open(path, encoding="utf-8") as file:
        report = json.load(file)
    for source in report["fileReports"]:
        for mutant in source["appliedOperators"]:
            if mutant["testSuiteOutcome"] == "passed":
                point = mutant["mutationPoint"]
                change = mutant["mutationSnapshot"]
                print(f"survived: {source['fileName']}:{point['position']['line']}  "
                      f"{change['before']!r} became {change['after']!r}")
    score = report["globalMutationScore"]
    print(f"mutation score {score} ({report['numberOfKilledMutants']} of "
          f"{report['totalAppliedMutationOperators']} mutants noticed, minimum {minimum})")
    return 0 if score >= minimum else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], int(sys.argv[2])))
