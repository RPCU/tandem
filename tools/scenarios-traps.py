#!/usr/bin/env python3
"""Traps of the test harness that shellcheck does not see, each met on the
game machine, where it cost minutes to hours: found in the scripts, before
a game starts.

  tools/scenarios-traps.py            check (exit 1 on a finding)
  tools/scenarios-traps.py --write    keep today's findings as known ones

In tools/scenarios/*.sh:
  fraction   `pause 1.5`: whole seconds only (an arithmetic error, no wait)
  partner    a two-game helper used without `# needs two games` at the start
             of a line of its own file: the partner stays in our session, and
             the next scenario finds a foreign player
  role       no `ensure ROLE` on a line of its own, in it or in what it
             sources: repair cannot tell which session to start again
  whole-log  the game's log searched from its first line: an earlier
             session's line answers (since, psince and expect read from the mark;
             run_lines is the whole run's, for what is said once a run)
  sleep      a wait of 2 s or more that says nothing of why no condition is
             waited for (a comment on it, or just above)
  zero       a loop over what a log gave whose checks are all inside it: with
             nothing to loop over, it passes
In those and in tools/scenario.sh, game.sh, sweep.sh, instance.sh:
  globs      a command over ssh with two globs or more: the game machine's
             shell is zsh, where one that matches nothing cancels the command
  list       `$list` unquoted in a command over ssh: zsh does not split it
  no-limit   a loop that waits with no limit of its own

A finding that is right where it is says why on its line or just above:
`# harness: TRAP: why`. tools/scenarios-traps.known holds those older than
the check: it only shrinks.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KNOWN = ROOT / "tools/scenarios-traps.known"
SCENARIOS = ROOT / "tools/scenarios"
HARNESS = ["scenario.sh", "game.sh", "sweep.sh", "instance.sh"]
PARTNER = re.compile(
    r"^\s*(?:if |then |! )*(partner_join|pcmd|pquery|pmark|pat|pwalk|pcross|pshot|shotpair|expect_partner\w*"
    r"|reject_partner|await_pvalue|await_preport|boss_fight|pnear)\b", re.M)
REMOTE = re.compile(r"(?<![\w-])(?:remote|remote_exec|ssh)\b[^\n]*?\s([\"'])")
GLOB = re.compile(r"(?<![\w=\\])(?:'[^']*'|[\w./$\\{}-])*\*(?:'[^']*'|[\w./-])*")


def code(text):
    """The lines, those that are only a comment emptied."""
    return ["" if line.lstrip().startswith("#") else line for line in text.split("\n")]


def sourced(path):
    """The file and the scenarios it sources, itself first."""
    files, queue = [], [path]
    while queue:
        at = queue.pop(0)
        if at in files or not at.exists():
            continue
        files.append(at)
        queue += [ROOT / name for name in re.findall(r"^\s*(?:source|\.) (tools/scenarios/[\w./-]+)", at.read_text(), re.M)]
    return files


def remotes(text):
    """(line number, command) of each command given to ssh in quotes."""
    for m in REMOTE.finditer(text):
        begin = text.rfind("\n", 0, m.start()) + 1
        if text[begin:].lstrip().startswith("#"):
            continue
        quote, at, end = m.group(1), m.end(), m.end()
        while end < len(text) and text[end] != quote:
            end += 2 if text[end] == "\\" and quote == '"' else 1
        yield text.count("\n", 0, m.start()) + 1, text[at:end], quote
    # A command kept in a variable that one of those uses ($run_log).
    for m in re.finditer(r"^(\w+)='([^']*)'", text, re.M):
        if re.search(rf"(?:remote|ssh)\b[^\n]*\${m.group(1)}\b", text):
            yield text.count("\n", 0, m.start()) + 1, m.group(2), "'"


def loops(lines):
    """(line number, head, body) of each while and until loop."""
    for n, line in enumerate(lines):
        m = re.match(r"(\s*)(while|until)\b(.*)", line)
        if not m:
            continue
        body = []
        for later in lines[n + 1:]:
            if re.match(rf"{m.group(1)}done\b", later):
                body.append(later)
                break
            body.append(later)
        yield n + 1, m.group(3), "\n".join(body)


def shared(text):
    """The traps of any harness script: (line, trap, what)."""
    for number, command, quote in remotes(text):
        for part in re.split(r"[;|\n]|&&", command):
            # The words outside the remote command's own quotes.
            bare = re.sub(r"\\\"(?:[^\"\\]|\\[^\"])*\\\"|\"[^\"]*\"", '""', part) if quote == '"' else part
            bare = re.sub(r"'[^']*'", "''", bare)
            globs = [w for w in bare.split() if re.search(r"(?<!\\)\*", w) and not re.search(r"\$\{|\$\(|=", w)]
            # (ls FILE GLOB lists nothing either, FILE there or not.)
            others = [w for w in bare.split()[1:] if not w.startswith("-") and w not in globs and re.search(r"[\w'\"]", w) and ">" not in w]
            if (len(globs) > 1 or globs and others and re.match(r"\s*(ls|cat|rm)\b", part)) and not re.match(r"\s*(sed|awk|grep)\b", part):
                yield number, "globs", f"{' '.join(globs)}: one that matches nothing cancels the command (zsh)"
            dollar = r"\\\$" if quote == '"' else r"\$"
            m = re.match(rf"\s*(?:do |then )?(?:for \w+ in|cat|rm(?: -\w+)*|kill(?: -\w+)*|ls(?: -\w+)*) {dollar}(\w+)\b(?!\S*[/.])", part)
            if m and m.group(1) in LISTS and '"$' not in part:
                yield number, "list", f"${m.group(1)} is one word in zsh"
    lines = code(text)
    for number, head, body in loops(lines):
        if re.search(r"\bread\b|\$#|SECONDS|\(\(|-gt|-lt|-ge|-le|\bpids\b", head):
            continue
        if not re.search(r"SECONDS|\(\(|-gt|-ge|-lt|-le|timeout", body):
            yield number, "no-limit", "a wait with no limit of its own"


LISTS = {"files", "pids", "list", "names", "logs", "all"}


def scenario(path):
    """The traps of a scenario's own file."""
    text = path.read_text()
    lines = code(text)
    whole = "\n".join(lines)
    files = sourced(path)
    for number, line in enumerate(lines, 1):
        if re.search(r"^\s*pause (?:[0-9]*\.[0-9]|\"?\$\{\w+:-[0-9]*\.[0-9])", line):
            yield number, "fraction", "pause takes whole seconds"
        m = re.match(r"\s*(?:pause|sleep) ([0-9]+)(?:\s*$|\s*[^#\s0-9.][^#]*$)", line)
        if m and int(m.group(1)) >= 2 and not text.split("\n")[number - 2].lstrip().startswith("#"):
            yield number, "sleep", f"{m.group(1)} s, and nothing says why no condition is waited for"
    both = "\n".join("\n".join(code(f.read_text())) for f in files)
    if PARTNER.search(both) and not re.search(r"^# needs two games", text, re.M):
        yield 1, "partner", f"{PARTNER.search(both).group(1)} without '# needs two games' in this file"
    if not any(re.search(r"^\s*ensure (host|join|off)\b", f.read_text(), re.M) for f in files) and not re.search(r"^boss_fight\b", whole, re.M):
        yield 1, "role", "no 'ensure ROLE' on a line of its own, here or in what it sources"
    for number, command, _ in remotes(text):
        if re.search(r"\b(grep|cat|sed|awk)\b", command) and re.search(r"mark_file|log_file|tandem-\*\.log", command):
            if not re.search(r"tail -n \+|\\?\$\(\(|-ge |wc -l", command):
                yield number, "whole-log", "the game's log from its first line"
    for m in re.finditer(r"^([ \t]*)(?:while [^\n]*\bread\b[^\n]*; do|for \w+ in [^\n]*(?:\$\(|\[@\])[^\n]*; do)\n(.*?)^\1done\b([^\n]*)", whole, re.M | re.S):
        head, body, tail = m.group(0).split("\n", 1)[0], m.group(2), m.group(3)
        logs = re.search(r"since|psince|\blog\b|\$now|awk|sed|grep", head + tail)
        if not logs or not re.search(r"\b(fail|expect_value|expect_changed)\b", body):
            continue
        # A count, or a check of what the loop left, after it.
        after = whole[m.end():m.end() + 1500]
        counted = set(re.findall(r"\b(\w+)=\$\(\((?:\w+) \+ 1\)\)|\b(\w+)\+=\(|\(\((\w+)\+\+\)\)", body))
        names = {n for group in counted for n in group if n}
        arrays = re.findall(r"\$\{(\w+)\[@\]\}", head)
        if any(re.search(rf"\b{n}\b", after) for n in names) or any(re.search(rf"#{a}\[@\]", whole) for a in arrays):
            continue
        yield whole.count("\n", 0, m.start()) + 1, "zero", "every check is inside a loop that may have nothing to loop over"


def findings():
    for path in sorted(SCENARIOS.glob("*.sh")) + [ROOT / "tools" / n for n in HARNESS]:
        text = path.read_text()
        lines = text.split("\n")
        found = list(shared(text)) + (list(scenario(path)) if path.parent == SCENARIOS else [])
        for number, trap, what in sorted(found):
            said = lines[number - 1] + "\n" + (lines[number - 2] if number > 1 else "")
            if re.search(rf"# harness: {trap}: \S", said):
                continue
            yield path, number, trap, what, re.sub(r"\s+", " ", lines[number - 1].strip())[:120]


def main():
    write = sys.argv[1:] == ["--write"]
    if sys.argv[1:] and not write:
        sys.exit(__doc__)
    found = list(findings())
    keys = [f"{path.name}\t{trap}\t{line}" for path, _, trap, _, line in found]
    if write:
        KNOWN.write_text("".join(sorted({k + "\n" for k in keys})))
        print(f"{len(set(keys))} known findings written")
        return 0
    known = set(KNOWN.read_text().splitlines()) if KNOWN.exists() else set()
    new = 0
    for key, (path, number, trap, what, line) in zip(keys, found):
        if key in known:
            continue
        new += 1
        print(f"{path.relative_to(ROOT)}:{number}: {trap}: {what}\n    {line}", file=sys.stderr)
    gone = known - set(keys)
    for key in sorted(gone):
        print(f"tools/scenarios-traps.known: no longer found, take it out: {key}", file=sys.stderr)
    if new or gone:
        return 1
    print(f"no new trap in {len(list(SCENARIOS.glob('*.sh')))} scenarios and the harness ({len(known)} known, older than the check)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
