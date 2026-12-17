#!/usr/bin/env python3
"""Every alert has a runbook (docs/runbooks/alerts): its `runbook` annotation names a file that exists and a
section headed with the alert's name. Run by CI; standard library only."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RULES = ["infra/observability/prometheus/alerts.yml", "infra/observability/prometheus/slo-rules.yml"]


def anchors(path):
    """GitHub-style anchors of a markdown file's headings."""
    out = set()
    for line in path.read_text().splitlines():
        m = re.match(r"#+\s+(.*)", line)
        if m:
            out.add(re.sub(r"[^a-z0-9 _-]", "", m.group(1).strip().lower()).replace(" ", "-"))
    return out


def main():
    problems, seen = [], set()
    for rules in RULES:
        # Each rule starts at "- alert:" or "- record:"; the runbook annotation sits inside the alert's block.
        for block in re.split(r"\n\s*- (?=alert:|record:)", (ROOT / rules).read_text()):
            m = re.match(r"alert: (\S+)", block)
            if not m:
                continue
            alert = m.group(1)
            seen.add(alert)
            r = re.search(r"^\s+runbook: (\S+)", block, re.M)
            if not r:
                problems.append(f"{rules}: {alert} has no runbook annotation")
                continue
            file, _, anchor = r.group(1).partition("#")
            path = ROOT / file
            if not path.is_file():
                problems.append(f"{rules}: {alert} points at {file}, which does not exist")
            elif anchor != alert.lower() or anchor not in anchors(path):
                problems.append(f"{rules}: {alert} needs a section '## {alert}' in {file} and the link #{alert.lower()}")
    for p in problems:
        print(p)
    print(f"{len(seen)} alerts, {len(problems)} without a runbook")
    if not seen:
        problems.append("no alerts found: has the rule format changed?")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
