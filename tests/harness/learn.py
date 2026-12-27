#!/usr/bin/env python3
"""Learns the story of a scenario: what a healthy game says and answers in
it, so that the fake game can play it (tests/harness/fakegame.py).

  learn.py [--corpus FILE] [-j N] NAME...   (all: every scenario)

The scenario runs, and each line it looks for is given to it, a real one
when the corpus (corpus.py) holds one, else the shortest the pattern finds,
bound to what came before it (a command, a mark, a mock player's start). A
value it refuses is changed to one it takes. Then it runs again on the
story alone. What it cannot pass is reported with the last failure.
"""

import argparse
import collections
import concurrent.futures
import json
import pickle
import re
import sys
from pathlib import Path

import patterns
import stage

HERE = Path(__file__).resolve().parent
NEVER = re.compile(
    r"watchdog|landing lost|referee|beside the script tick|mismatch|test reset|test query: unknown|redscript"
    r"|crash|teleport: settled|degraded: registry"
)
ONCE = re.compile(r"^:|:(\(mark\)|start|key )")
NUMBER = re.compile(r"-?[0-9]+(?:\.[0-9]+)?")


class Learning:
    def __init__(self, name, corpus, story):
        self.name, self.corpus, self.story = name, corpus, story
        self.refused, self.banned = set(), set()
        self.fresh = []  # what this run added: (moment, entry, key)

    def answer(self, what, usual):
        by_name = self.corpus["queries"].get(what, {})
        values = by_name.get(self.name) or ([] if usual else [v for vs in by_name.values() for v in vs])
        if not values:
            return usual or "0"
        return collections.Counter(values).most_common(1)[0][0]

    def grep(self, world, parents, args, tool="grep", source_=None):
        parsed = {"grep": patterns.of_grep, "sed": patterns.of_sed, "awk": patterns.of_awk}[tool](args)
        if not parsed:
            return
        pattern, files = parsed
        looked = patterns.compiled(pattern)
        if looked is None or NEVER.search(pattern) or looked.search(""):
            return
        files = [f for f in files if not f.startswith("-")]
        kind = {"peer": ("peer",), "peer2": ("peer",)}.get(source_, (source_,))
        if source_:
            # A helper's: the last read of that log.
            read = next((r for r in reversed(world.reads) if r[1] in kind), None)
            if read is None and source_.startswith("peer"):
                logs = world.peer_logs()
                read = (None, "peer", str(logs[source_]), 0) if source_ in logs else None
            if read is None and source_ in ("ours", "partner"):
                name = world.names()[1 if source_ == "partner" else 0]
                game = world.games.get(name)
                read = (None, source_, str(game.log), 0) if game and game.log else None
        elif files:
            read = (None, *source(world, files[-1]), 0) if source(world, files[-1]) else None
        else:
            near = [r for r in world.reads if not r[4] and set(r[0][1:2]) & set(parents[:2])]
            read = (near or world.reads or [None])[-1]
            for r in near:
                r[4] = True
        if not read:
            return
        _, who, path, line = read[:4]
        if who in ("ours", "partner"):
            game = world.of_path(path)
            who = game.name if game else None
        elif who == "peer":
            who = "peer2" if path.endswith("peer2.log") else "peer"
            path = world.root / "tree" / path
        if not who:
            return
        try:
            with open(path, errors="replace") as f:
                if any(looked.search(text.rstrip("\n")) for n, text in enumerate(f) if n >= line):
                    return
        except OSError:
            return
        key = f"{who} {pattern}"
        if key in self.refused:
            return
        text = self.line(pattern, looked, who)
        if text is None:
            return
        moment = world.last[1]
        # A command brings its lines each time it is given (a report asked
        # again until it says so); a mark, a start or a mock player's, once.
        if not ONCE.search(moment):
            moment = moment.rsplit("#", 1)[0]
        entry = [who, text, 0.3, pattern] + ([] if source_ else ["look"])
        says = self.story["says"].setdefault(moment, [])
        if any(e[0] == who and e[3] == pattern for e in says):
            return
        says.append(entry)
        self.fresh.append((moment, entry, key))
        world.utter(who, text)

    def line(self, pattern, looked, who):
        if not who.startswith("peer"):
            best = None
            for name, text in self.corpus["lines"]:
                if text not in self.banned and looked.search(text):
                    if name == self.name:
                        return text
                    best = best or text
            if best:
                return best
        text = patterns.sample(pattern)
        return text if looked.search(text) and text not in self.banned else None

    # ---- a run that failed: what to change ----
    def heal(self, output, world):
        failure = next((m.group(1) for m in [re.search(r"^  FAIL: (.*)", output, re.M)] if m), "")
        said = re.search(r"unexpected[^:]*: (.*)", failure)
        if said and self.drop(said.group(1)):
            return True
        value = re.search(r"value '(.*)', expected (\S+) '(.*)'", failure, re.S)
        if value and self.revalue(world, value.group(1), wanted(value.group(2), value.group(3), value.group(1)), asked_in_vain(output)):
            return True
        change = re.search(r"'(.*)' -> '(.*)' is not (\S+)", failure)
        if change and self.revalue(world, change.group(2), moved(change.group(1), change.group(3)), asked_in_vain(output)):
            return True
        # Something that had to move and answered the same place twice.
        still = re.search(r"\((-?[0-9][-0-9. ]*) -> \1\)", failure)
        if still:
            first, *rest = still.group(1).split(" ")
            if self.revalue(world, still.group(1), " ".join([plain(float(first) + 40), *rest])):
                return True
        numbers = re.search(r"not numbers: '(.*?)' (?:\S+) '(.*)'", failure)
        if numbers:
            odd = next((x for x in numbers.groups() if not NUMBER.fullmatch(x)), None)
            if odd is not None and self.revalue(world, odd, "1"):
                return True
        if self.fresh:
            return True
        # The last line given that a bare look took: perhaps one that must not
        # be there (a count of faults), taken back.
        for moment in reversed(list(self.story["says"])):
            for entry in reversed(self.story["says"][moment]):
                if len(entry) > 4 and entry[4] == "look":
                    self.refuse(moment, entry)
                    return True
        return False

    def refuse(self, moment, entry):
        self.refused.add(f"{entry[0]} {entry[3]}")
        self.story["says"][moment].remove(entry)

    def drop(self, line):
        for moment, entries in self.story["says"].items():
            for entry in entries:
                if entry[1][:100] in line or line[45:145] in entry[1]:
                    self.banned.add(entry[1])
                    entries.remove(entry)
                    return True
        return False

    def revalue(self, world, old, new, asks=1):
        """The latest answer or line that held the value holds the other. One
        a wait asked for `asks` times in vain holds it from its second ask on:
        put at the last, as many asks had to fit in the wait again, and on a
        slower machine they did not (`drive` in CI, 2026-12-27)."""
        if new is None or new == old:
            return False
        for key, n, value in reversed(world.asked):
            given = value if value is not None else self.answer(key.split(":", 1)[1], None)
            if key.split(":", 1)[1] in ("position", "world sim", "players", "world"):
                continue
            if given == old or re.search(rf"(?<![\w.]){re.escape(old)}(?![\w.])", given) and old:
                told = self.story["answers"].setdefault(key, [])
                if asks > 2:
                    n -= asks - 2
                    del told[n + 1 :]
                while len(told) <= n:
                    told.append(told[-1] if told else given)
                told[n] = new if given == old else re.sub(rf"(?<![\w.]){re.escape(old)}(?![\w.])", new, given, count=1)
                return True
        for moment in reversed(list(self.story["says"])):
            for entry in self.story["says"][moment]:
                token = rf"(?<![\w.]){re.escape(old)}(?![\w.])"
                if old and re.search(token, entry[1]):
                    text = re.sub(token, new, entry[1])
                    looked = patterns.compiled(entry[3])
                    if looked and looked.search(text) and text != entry[1]:
                        entry[1] = text
                        return True
        return False


def asked_in_vain(output):
    """How many times on end the failure's query was asked, each answered the
    same (await_value): the `query WHAT: VALUE` lines just before it."""
    lines = output[: output.index("  FAIL: ")].splitlines()
    asks = 0
    for line in reversed(lines):
        if line != lines[-1] or not line.startswith(("  query ", "  partner query ")):
            break
        asks += 1
    return max(asks, 1)


def source(world, path):
    if "peer" in Path(path).name and path.endswith(".log"):
        return "peer", path
    return ("ours", path) if world.of_path(path) else None


def wanted(op, want, old):
    try:
        number = float(want)
    except ValueError:
        number = None
    if op == "=":
        return want
    if op == "!=":
        return "other" if number is None else plain(number + 1)
    if op == "~":
        try:
            return patterns.sample(patterns.extended(want))
        except re.error:
            return None
    if number is None:
        return None
    step = 0.5 if number != int(number) or abs(number) <= 1 else 1
    return plain({"<": number - step, "<=": number, ">": number + step, ">=": number}[op])


def moved(before, how):
    try:
        number = float(before)
    except ValueError:
        return None
    if how in ("down", "up", "changed", "same"):
        return plain(number + {"down": -1, "up": 1, "changed": 1, "same": 0}[how])
    return plain(number + float(how))


def plain(number):
    return str(int(number)) if number == int(number) else f"{number:.3f}".rstrip("0")


def learn(name, corpus, tries=24, limit=0, partial=None):
    """(story or None, what stopped it, seconds of real time). After limit
    seconds what is learnt so far goes to the file partial, where the next
    call goes on from."""
    story = {"games": ["a", "b"], "says": {}, "answers": {}}
    if partial and partial.exists():
        story = json.loads(partial.read_text())
    learning, why, spent = Learning(name, corpus, story), "", 0.0
    for _ in range(tries):
        if limit and spent > limit:
            if partial:
                partial.write_text(json.dumps(story))
            return None, f"more to learn, so far: {why}", spent
        learning.fresh = []
        run = stage.run(name, story, learning=learning)
        spent += run.seconds
        why = run.why()
        if run.status == 0:
            again = stage.run(name, story)
            spent += again.seconds
            if again.status == 0:
                if partial:
                    partial.unlink(missing_ok=True)
                return story, "", spent
            why = "on the story alone: " + again.why()
            if not learning.heal(again.output, again.world):
                break
            continue
        if run.status is None:
            break
        if not learning.heal(run.output, run.world):
            break
    return None, why, spent


def one(job):
    name, corpus_path, limit, out = job
    global CORPUS
    if CORPUS is None:
        CORPUS = load(corpus_path)
    try:
        story, why, spent = learn(name, CORPUS, limit=limit, partial=out / f"{name}.partial" if limit else None)
    except Exception as error:  # noqa: BLE001 (reported per scenario)
        return name, None, f"learn.py: {error!r}", 0.0
    return name, story, why, spent


CORPUS = None


def load(path):
    if not path:
        # (No logs at hand: what real games most often answered each query.)
        usual = json.loads((HERE / "answers.json").read_text())
        return {"lines": [], "queries": {what: {"": [value]} for what, value in usual.items()}, "answers": {}}
    with open(path, "rb") as f:
        return pickle.load(f)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--corpus")
    ap.add_argument("-j", type=int, default=1)
    ap.add_argument("--out", type=Path, default=HERE / "stories")
    ap.add_argument("--limit", type=int, default=0, help="seconds a scenario may take now; the same call later goes on")
    ap.add_argument("--shard", default="1/1")
    ap.add_argument("--missing", action="store_true", help="only those with no story yet")
    ap.add_argument("names", nargs="+")
    args = ap.parse_args()
    names = stage.scenarios() if args.names == ["all"] else args.names
    # The boss fights last: each is some hundred steps on two games.
    names = sorted(names, key=lambda n: (n.startswith("boss-"), n))
    if args.missing:
        names = [n for n in names if not (args.out / f"{n}.json").exists()]
    part, parts = map(int, args.shard.split("/"))
    names = names[part - 1::parts]
    stage.prepare()
    args.out.mkdir(exist_ok=True)
    learnt = 0
    with concurrent.futures.ProcessPoolExecutor(args.j) as pool:
        jobs = [pool.submit(one, (n, args.corpus, args.limit, args.out)) for n in names]
        for job in concurrent.futures.as_completed(jobs):
            name, story, why, spent = job.result()
            if story:
                learnt += 1
                (args.out / f"{name}.json").write_text(json.dumps(story, indent=1, ensure_ascii=False) + "\n")
            print(f"{'learnt' if story else 'NOT'} {name} ({spent:.0f} s){': ' + why if why else ''}", flush=True)
    print(f"== {learnt}/{len(names)} stories learnt")
    return 0 if learnt == len(names) else 1


if __name__ == "__main__":
    sys.exit(main())
