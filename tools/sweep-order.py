#!/usr/bin/env python3
"""tools/sweep.sh --risk: the order that finds failures soonest.

  sweep.sh's order ("NAME<TAB>GROUP" lines) on stdin, the same lines out:
  the two games' ones first (a fifth of the set, half of its failures), then
  the others, by the chance to fail per minute, a game start counted once per
  group (one role and its tandem.ini keys); within a group the same way.
  Those that never failed in their last runs (3 at least) come after all the
  others: they fill what time is left. What must be last in its group (a
  scenario that stops or spends its game) or in the sweep ("last, ") stays so.

  tools/sweep-order.py [--since YYYY-MM-DD] [--why] [RESULTS...]
  tools/sweep-order.py --running ROLE[,KEY=VALUE...]

--running: the order kept, but the group the game already runs as (its
.started) comes first of its part (one game, two games, last): a sweep begun
after another needs no start for it.

The past: every results.txt of every worktree's .cache/sweeps since --since
(21 days), or the files named. A scenario never run counts as one that fails
half the time. --why: runs, failures and mean seconds after each line.
"""
import argparse
import collections
import datetime
import glob
import os
import re
import subprocess
import sys

START = 90.0  # a game start's seconds (testing.md, "Where the minutes go")


def results_files(since):
    trees = subprocess.run(["git", "worktree", "list", "--porcelain"], capture_output=True, text=True, check=False).stdout
    for tree in re.findall(r"^worktree (.*)$", trees, re.M) or ["."]:
        for path in glob.glob(f"{glob.escape(tree)}/.cache/sweeps/*/results.txt"):
            if os.path.getmtime(path) >= since:
                yield path


def past(paths):
    runs = collections.defaultdict(lambda: [0, 0, 0.0])
    for path in sorted(set(paths)):
        with open(path, errors="replace") as lines:
            for line in lines:
                cells = line.rstrip("\n").split("\t")
                if len(cells) < 4 or not cells[2].isdigit() or cells[3] in ("abort", "launch", "dns"):
                    continue  # (no word on the scenario itself)
                run = runs[cells[0]]
                run[0] += 1
                run[1] += cells[1] != "PASS"
                run[2] += int(cells[2])
    return runs


def running_first(lines, running):
    parts = collections.OrderedDict()
    for line in lines:
        group = line.rstrip("\n").partition("\t")[2].split("\t")[0]
        part, role = re.match(r"((?:last, )?(?:two games, )?)(.*)", group).groups()
        parts.setdefault(part, []).append((",".join(role.split()) != running, line))
    return [line for entries in parts.values() for _, line in sorted(entries, key=lambda entry: entry[0])]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--since", type=datetime.date.fromisoformat, default=datetime.date.today() - datetime.timedelta(days=21))
    parser.add_argument("--why", action="store_true")
    parser.add_argument("--running")
    parser.add_argument("results", nargs="*")
    args = parser.parse_args()
    if args.running is not None:
        sys.stdout.writelines(running_first(sys.stdin, args.running))
        return
    since = datetime.datetime.combine(args.since, datetime.time()).timestamp()
    runs = past(args.results or results_files(since))

    def chance(name):
        count, failed, _ = runs.get(name, (0, 0, 0))
        return (failed + 0.5) / (count + 1)

    def seconds(name):
        count, _, total = runs.get(name, (0, 0, 0))
        return total / count if count else 90.0

    def text_of(name):
        try:
            with open(f"tools/scenarios/{name}.sh") as file:
                return file.read()
        except OSError:
            return ""

    def stops(name):
        return bool(re.search(r"^[^#\n]*\$game stop|^# spends the game", text_of(name), re.M))

    # (Those of one save together: each loaded once, tools/saves.sh.)
    def saves(name):
        if os.environ.get("TANDEM_USE_SAVES") != "1":
            return []
        return re.findall(r"^# (?:partner )?save: .*", text_of(name), re.M)

    groups = collections.defaultdict(list)
    for line in sys.stdin:
        name, _, group = line.rstrip("\n").partition("\t")
        if not name:
            continue
        count, failed, _ = runs.get(name, (0, 0, 0))
        block = 2 if group.startswith("last, ") else 1 if count >= 3 and not failed else 0
        groups[block, not re.match(r"(last, )?two games, ", group), group].append(name)
    order = sorted(
        groups.items(),
        key=lambda item: (item[0][0], item[0][1], -sum(map(chance, item[1])) / (START + sum(map(seconds, item[1]))), item[0][2]),
    )
    for (_, _, group), names in order:
        for name in sorted(names, key=lambda n: (stops(n), saves(n), -chance(n) / seconds(n), n)):
            why = ""
            if args.why:
                count, failed, _ = runs.get(name, (0, 0, 0))
                why = f"\t{failed} of {count} failed, {seconds(name):.0f} s"
            print(f"{name}\t{group}{why}")


if __name__ == "__main__":
    main()
