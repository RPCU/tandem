#!/usr/bin/env python3
"""Check tools/scenarios/*.sh against what they drive, without the game.

A scenario is a few lines of helpers (tools/scenario.sh) and runs only
against the real game: a mock-player flag that was renamed, a `cmd` the
scripts no longer take or a helper that does not exist shows up minutes into
an in-game run. Checked here:

- every `--flag` a scenario passes exists in the mock player's command line
  (a "--flag" literal in peer/), in the pilot's, or in tools/;
- the first word of every `cmd ...` (a partner game's `pcmd ...`) is a command the scripts take (a string
  literal that is, or begins with, that word in scripts/tandem);
- every helper a scenario calls is a function of tools/scenario.sh (or a
  shell word);
- every `query VAR WHAT` and `cmd test query WHAT` asks a query
  scripts/tandem/TestQuery.reds answers, every `expect_value` has a known
  operator and `expect_changed` a known change, and the variables they
  compare are set in the scenario.

Usage: tools/scenarios-check.py   (exit 1 on a finding)
"""

import re
import shlex
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHELL = {
    "if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac", "return", "local", "sleep",
    "echo", "printf", "grep", "pkill", "pgrep", "true", "false", "test", "[", "[[", "wait", "kill", "rm", "mkdir",
    "cat", "head", "tail", "sed", "awk", "ssh", "scp", "export", "read", "shift", "set", "unset", "trap", "break",
    "continue", "exit", "source", ".", "!", "{", "}", "cp", "mv", "touch", "date", "seq", "tr", "cut", "wc", "sort",
    "tools/game.sh", "tools/instance.sh", "build/linux/peer/tandem-peer", "python3", "timeout", "nohup", "until",
    "magick",
}


def code_lines(path: Path):
    """(number, line) without comments and continuation breaks."""
    pending, start = "", 0
    for number, line in enumerate(path.read_text().splitlines(), 1):
        stripped = re.sub(r"(^|\s)#.*$", "", line) if "'" not in line and '"' not in line else line
        if stripped.lstrip().startswith("#"):
            continue
        if not pending:
            start = number
        if stripped.endswith("\\"):
            pending += stripped[:-1] + " "
            continue
        yield start, pending + stripped
        pending = ""


CHANGES = re.compile(r"down|up|same|changed|[+-]?[0-9]+(\.[0-9]+)?|\$\{?\w+\}?|\$\(\(.*\)\)")
OPERATORS = {"=", "!=", "~", "<", "<=", ">", ">="}


def check_queries(where: str, line: str, queries: set, assigned: set, globals_: set) -> int:
    """`query VAR WHAT`, `cmd test query WHAT`, `expect_value`, `expect_changed`:
    a query the scripts answer, into none of the harness's own variables ($out
    is the evidence folder), a known operator or change, and variables the
    scenario sets (a typo'd one would compare an empty value)."""
    try:
        words = shlex.split(line, comments=True)
    except ValueError:
        return 0
    if not words:
        return 0
    problems, what = 0, None
    if words[0] in ("query", "pquery"):
        if len(words) < 3 or not re.fullmatch(r"[A-Za-z_]\w*", words[1]):
            print(f"{where}: query VAR WHAT [ARGS]: {' '.join(words[1:])}", file=sys.stderr)
            return 1
        if words[1] in globals_:
            print(f"{where}: query {words[1]} would overwrite tools/scenario.sh's own ${words[1]}", file=sys.stderr)
            problems += 1
        what = words[2]
    elif words[0] in ("await_value", "await_pvalue", "await_changed"):
        # await_value VAR OP WANT SECS WHAT…, await_changed VAR BEFORE HOW
        # SECS WHAT… (tools/scenario.sh): a query, its check, a ceiling.
        if len(words) < 6 or not re.fullmatch(r"[A-Za-z_]\w*", words[1]) or not re.fullmatch(r"\d+", words[4]):
            print(f"{where}: {words[0]} VAR {'OP WANT' if words[0] != 'await_changed' else 'BEFORE HOW'} SECS WHAT [ARGS]: {' '.join(words[1:])}", file=sys.stderr)
            return 1
        if words[1] in globals_:
            print(f"{where}: {words[0]} {words[1]} would overwrite tools/scenario.sh's own ${words[1]}", file=sys.stderr)
            problems += 1
        if words[0] != "await_changed" and words[2] not in OPERATORS:
            print(f"{where}: {words[0]} has no operator '{words[2]}' ({' '.join(sorted(OPERATORS))})", file=sys.stderr)
            problems += 1
        if words[0] == "await_changed" and not CHANGES.fullmatch(words[3]):
            print(f"{where}: await_changed has no change '{words[3]}' (down, up, same, changed, N, +N, -N)", file=sys.stderr)
            problems += 1
        for name in re.findall(r"\$\{?(\w+)", " ".join(words[2:4])):
            if name not in assigned and not name.isdigit():
                print(f"{where}: ${name} is set nowhere in the scenario (query {name} ...?)", file=sys.stderr)
                problems += 1
        what = words[5]
    elif words[0] in ("cmd", "pcmd") and words[1:3] == ["test", "query"] and len(words) > 3:
        what = words[3]
    if what is not None and what not in queries:
        print(f"{where}: no query '{what}' in scripts/tandem/TestQuery.reds ({', '.join(sorted(queries))})", file=sys.stderr)
        problems += 1
    if words[0] in ("expect_value", "expect_changed"):
        if len(words) != 4:
            print(f"{where}: {words[0]} takes 3 arguments", file=sys.stderr)
            return problems + 1
        if words[0] == "expect_value" and words[2] not in OPERATORS:
            print(f"{where}: expect_value has no operator '{words[2]}' ({' '.join(sorted(OPERATORS))})", file=sys.stderr)
            problems += 1
        if words[0] == "expect_changed" and not CHANGES.fullmatch(words[3]):
            print(f"{where}: expect_changed has no change '{words[3]}' (down, up, same, changed, N, +N, -N)", file=sys.stderr)
            problems += 1
        for name in re.findall(r"\$\{?(\w+)", " ".join(words[1:])):
            if name not in assigned and not name.isdigit():
                print(f"{where}: ${name} is set nowhere in the scenario (query {name} ...?)", file=sys.stderr)
                problems += 1
    return problems


def check_peer_flags() -> int:
    """Every option of tandem-peer's usage has a test value in
    tests/peer_flags.sh and a parser (a "--flag" outside the usage): CI's
    core tests ran that test after #416 merged flags without values
    (2026-12-05); it needs the peer built, this does not."""
    main_cpp = (ROOT / "peer/src/main.cpp").read_text(errors="replace")
    start = main_cpp.index("void Usage(")
    end = main_cpp.index("\n}\n", start)
    usage = set(re.findall(r'"  (--[a-z0-9][a-z0-9-]*)', main_cpp[start:end]))
    rest = main_cpp[:start] + main_cpp[end:]
    for path in (ROOT / "peer").rglob("*.[ch]pp"):
        if path.name != "main.cpp":
            rest += path.read_text(errors="replace")
    parsed = set(re.findall(r'"(--[a-z0-9][a-z0-9-]*)"', rest))
    # A flag whose usage names no value, parsed where values are taken: it
    # swallows the option after it.
    flags = set(re.findall(r'"  (--[a-z0-9-]+)  +[^A-Z ]', main_cpp[start:end]))
    alone = main_cpp[main_cpp.index('if (flag == "--check") {') : main_cpp.index("const auto value = args[++i];")]
    swallows = sorted(flags - set(re.findall(r'flag == "(--[a-z0-9-]+)"', alone)))
    values = set(re.findall(r'\["(--[a-z0-9-]+)"\]=', (ROOT / "tests/peer_flags.sh").read_text()))
    problems = 0
    if not usage:
        print("peer/src/main.cpp: no option found in Usage()", file=sys.stderr)
        return 1
    for flag in sorted(usage - values):
        print(f"tests/peer_flags.sh: {flag} (tandem-peer's usage) has no test value: add one", file=sys.stderr)
        problems += 1
    for flag in sorted(usage - parsed):
        print(f"peer/src/main.cpp: {flag} is in the usage, parsed nowhere", file=sys.stderr)
        problems += 1
    for flag in swallows:
        print(f"peer/src/main.cpp: {flag} takes no value in the usage, but is parsed among those that do: it swallows the option after it", file=sys.stderr)
        problems += 1
    return problems


# `| grep -q` stops reading at its first match: under pipefail the writer's
# SIGPIPE (141) fails the pipeline, so a match more than a pipe's buffer
# before the end reads as none (travel, three-players, proof-wreck,
# 2026-12-01). `has` (tools/scenario.sh) reads to the end. Text inside
# quotes runs elsewhere (ssh's shell, no pipefail).
GREP_Q = re.compile(r"(?<!\|)\|(?!\|)\s*grep\s+-[A-Za-z]*q")
PIPEFAIL_SCRIPTS = ("tools/scenario.sh", "tools/game.sh", "tools/sweep.sh", "tools/instance.sh")


def check_grep_q(paths) -> int:
    problems = 0
    for path in paths:
        for number, line in code_lines(path):
            plain = re.sub(r"'[^']*'|\"(?:\\.|[^\"\\])*\"", '""', line)
            if GREP_Q.search(plain):
                print(f"{path.relative_to(ROOT)}:{number}: '| grep -q' under pipefail fails on an early match (SIGPIPE): '| has' (tools/scenario.sh) or grep -c", file=sys.stderr)
                problems += 1
    return problems


def flags_in(text):
    """The --flags of a piece of text (a usage text, a scenario's line)."""
    return set(re.findall(r"(?<![\w-])(--[a-z0-9][a-z0-9-]*)", re.sub(r"\$\{\w+:-", " ", text)))


def function_body(text, start_pattern):
    """The text of the function whose header matches start_pattern (C++: to
    the first closing brace at column 0; shell: the same)."""
    m = re.search(start_pattern, text, re.M)
    if not m:
        return ""
    end = text.find("\n}\n", m.start())
    return text[m.start():end if end >= 0 else len(text)]


def mode_flags():
    """Each tandem-peer mode's options, from its own usage text: host and
    join tandem-peer's (Usage()), sim and sim-fuzz the simulator's
    (SimUsage()), shape its own (Shape()'s usage line)."""
    main_cpp = (ROOT / "peer/src/main.cpp").read_text(errors="replace")
    main = flags_in("".join(re.findall(r'"([^"]*)"', function_body(main_cpp, r"void Usage\("))))
    sim_cpp = (ROOT / "peer/sim/src/game.cpp").read_text(errors="replace")
    sim = set(re.findall(r'"  (--[a-z0-9][a-z0-9-]*)', function_body(sim_cpp, r"^int SimUsage\(")))
    sim |= flags_in("".join(re.findall(r'"(\s*tandem-peer sim[^"]*)"', function_body(sim_cpp, r"^int SimUsage\("))))
    shape = set()
    for usage in re.findall(r'Usage\("(shape [^)]*)\)', main_cpp, re.S):
        shape |= flags_in(usage)
    return {"host": main, "join": main, "sim": sim, "sim-fuzz": sim, "shape": shape}


def harness_flags():
    """The flags the harness adds to a mock player's own (tools/game.sh's
    peer, tools/scenario.sh's peer2): its golden trace, its port."""
    added = set()
    game = (ROOT / "tools/game.sh").read_text()
    harness = (ROOT / "tools/scenario.sh").read_text()
    for body in (function_body(game, r"^peer\(\) \{"), function_body(game, r"^on_port\(\) \{"),
                 function_body(harness, r"^peer2\(\) \{")):
        added |= set(re.findall(r"args\+=\(\s*(--[a-z0-9][a-z0-9-]*)", body))
        added |= set(re.findall(r"printf '%s\\n' (--[a-z0-9][a-z0-9-]*)", body))
    return added


# A mock player started by a scenario: its mode (the first word after),
# through the harness (which adds its own flags) or as a program.
HARNESS_MODES = {"peer": None, "peer2": None, "host_world": "host", "play": "join"}


def mode_problems(where_lines, modes, added, assigned):
    """Every flag a mock player is given is one its mode takes: `sim` took
    the harness's `--trace FILE` before it had one (soak-host, soak-guest,
    b29). assigned: a scenario variable's assigned texts (its flags count
    where it is expanded)."""
    problems = []
    for where, line in where_lines:
        plain = re.sub(r"'[^']*'|\"[^\"]*\"", lambda m: " " if "--" not in m.group(0) else m.group(0)[1:-1], line)
        words = plain.split()
        if not words:
            continue
        mode, rest, harnessed = None, "", False
        if words[0] in HARNESS_MODES:
            mode = HARNESS_MODES[words[0]] or (words[1] if len(words) > 1 else None)
            rest, harnessed = " ".join(words[1 if HARNESS_MODES[words[0]] else 2:]), True
        elif m := re.search(r"(?:^|[\s/])tandem-peer\s+([a-z][a-z-]*)(.*)", plain):
            mode, rest = m.group(1), m.group(2)
        if mode not in modes:
            continue
        given = flags_in(rest)
        for name in re.findall(r"\$\{?(\w+)", rest):
            for text in assigned.get(name, ()):
                given |= flags_in(text)
        for flag in sorted(given - modes[mode]):
            problems.append(f"{where}: tandem-peer {mode} takes no {flag} (its usage text)")
        if harnessed:
            for flag in sorted(added - modes[mode]):
                problems.append(f"{where}: the harness adds {flag} to every mock player, which tandem-peer {mode} does not take (its usage text)")
    return problems


def harness_functions(text):
    """{name: body} of the harness's shell functions."""
    out, name, body = {}, None, []
    for line in text.splitlines():
        if name:
            if line == "}":
                out[name], name = "\n".join(body), None
            else:
                body.append(line)
            continue
        if m := re.match(r"(\w+)\(\) \{(.*)$", line):
            if m.group(2).rstrip().endswith("}"):  # on one line
                out[m.group(1)] = m.group(2)
            else:
                name, body = m.group(1), [m.group(2)]
    return out


def rewriters(functions):
    """The harness's functions that rewrite the Steam game's port (27450)
    into this game's in what they are given, and per function the
    variables it hands to one of them."""
    rewriting = {name for name, body in functions.items() if re.search(r"27450/", body)} | {"peer"}
    handed = {}
    for name, body in functions.items():
        for line in body.splitlines():
            words = line.split()
            if words and words[0] in rewriting:
                handed.setdefault(name, set()).update(re.findall(r"\$\{?([A-Z][A-Z0-9_]*)", line))
    return rewriting, handed


def port_problems(where_lines, rewriting, handed):
    """A port of a program the scenario runs itself (tandem-peer shape's
    LISTEN), written 27450, given to a helper that rewrites 27450 into the
    game's port: proof-loss-cover's shaper listened on 27450 and the
    partner, told it through pcmd, joined 27550 (b29)."""
    problems, values, ports = [], {}, set()
    for where, line in where_lines:
        for name, value in re.findall(r"(?:^|[\s;])(\w+)=(\S+)", line):
            values.setdefault(name, []).append(value)
        if m := re.search(r"tandem-peer\s+shape\s+\"?\$\{?(\w+)", line):
            ports.add(m.group(1))
    ports = {p for p in ports if any("27450" in v for v in values.get(p, ()))}
    # (and what is made of one: an address)
    grew = True
    while grew:
        grew = False
        for name, vals in values.items():
            if name not in ports and any(re.search(r"\$\{?(" + "|".join(ports) + r")\b", v) for v in vals if ports):
                ports.add(name)
                grew = True
    if not ports:
        return problems
    for where, line in where_lines:
        words = line.split()
        if not words:
            continue
        used = set(re.findall(r"\$\{?(\w+)", line)) & ports
        if words[0] in rewriting and used:
            problems.append(f"{where}: ${sorted(used)[0]} holds 27450 for a program of the scenario's own, which {words[0]} rewrites into the game's port: give it another way (pgame cmd, as partner_join)")
        if words[0] in handed:
            for name in sorted(handed[words[0]] & ports):
                problems.append(f"{where}: {words[0]} hands ${name} (27450 for a program of the scenario's own) to a helper that rewrites 27450 into the game's port")
    return problems


# A value read from a log since the mark: `$(since | grep … 'RE')`.
SINCE_READ = re.compile(r"\$\((p?)since\s*\|\s*grep\s+(?:-\w+\s+)*'([^']+)'")
MARKS = {"mark": "", "pmark": "p"}
# What awaits a line one of its commands writes, on our game's log (""), or
# the partner's ("p"): await_report SECS 'RE' COMMAND... (tools/scenario.sh).
REPORTS = {"await_report": "", "await_preport": "p"}
COMMANDS = {"cmd": "", "pcmd": "p"}


def literal_lead(regex):
    """The literal text a regex starts with."""
    out = []
    i = 0
    while i < len(regex):
        c = regex[i]
        if c == "\\" and i + 1 < len(regex) and not regex[i + 1].isalnum():
            out.append(regex[i + 1])
            i += 2
            continue
        if c in ".[]()*+?{}|^$\\":
            if c in "*+?{" and out:
                out.pop()
            break
        out.append(c)
        i += 1
    return "".join(out)


def mark_problems(where_lines):
    """A value read from the log since a mark whose line a command's report
    wrote before that mark, the command not sent again after it: the line
    is behind the mark, and the read finds nothing (pair-phone-choices read
    the partner's name after its mark: "Ask  to join you", b29)."""
    problems = []
    awaited = {"": [], "p": []}  # [where, lead, command, renewed since the mark]
    for where, line in where_lines:
        try:
            words = shlex.split(line, comments=True)
        except ValueError:
            continue
        if not words:
            continue
        if words[0] in MARKS and len(words) == 1:
            for entry in awaited[MARKS[words[0]]]:
                entry[3] = False
            continue
        for m in SINCE_READ.finditer(line):
            side, lead = m.group(1), literal_lead(m.group(2))
            if len(lead) < 12:
                continue
            alike = [e for e in awaited[side] if len(e[1]) >= 12 and (e[1].startswith(lead) or lead.startswith(e[1]))]
            if alike and not any(e[3] for e in alike):
                problems.append(f"{where}: reads '{m.group(2)}' since the mark, a line `{alike[-1][2]}` wrote before it ({alike[-1][0]}) and not sent since: read it before the mark")
        sent = None
        if words[0] in COMMANDS and len(words) > 1:
            side, sent = COMMANDS[words[0]], " ".join(words[1:])
        elif words[0] in REPORTS and len(words) > 3:
            side, sent = REPORTS[words[0]], " ".join(words[3:])
            awaited[side].append([where, literal_lead(words[2]), sent, True])
        if sent:
            for entry in awaited[side]:
                if sent.startswith(entry[2]):
                    entry[3] = True
    return problems


def self_check():
    """The mistakes these checks were written for are still found."""
    assert GREP_Q.search("since | grep -qE 'x'") and GREP_Q.search("$log | grep -qF y")
    assert not GREP_Q.search("since | has -E 'x'")
    # soak-host: sim had no --trace FILE when the harness gave it one.
    modes = {"sim": {"--role", "--persona", "--trace-dir"}, "join": {"--mode", "--trace"}}
    soak = [("soak-host.sh:5", 'peer sim --role join "$ip:27450" --persona chaos')]
    assert mode_problems(soak, modes, {"--trace"}, {}) and not mode_problems(soak, modes, set(), {})
    assert mode_problems([("x:1", "peer sim --role join --trace f")], modes, set(), {})
    # proof-loss-cover: the shaper's 27450 told to the partner through pcmd.
    old = "partner_join() {\n  pcmd coop join \"${PARTNER_JOIN_ADDRESS:-127.0.0.1:$game_port}\"\n}\npcmd() {\n  text=${text//27450/$game_port}\n}\n"
    new = "partner_join() {\n  pgame cmd \"coop join $PARTNER_JOIN_ADDRESS\"\n}\npcmd() {\n  text=${text//27450/$game_port}\n}\n"
    cover = [("c:1", "shape_port=${SHAPE_PORT:-27450}"),
             ("c:2", 'nohup build/linux/peer/tandem-peer shape "$shape_port" "$ip:$game_port" &'),
             ("c:3", 'PARTNER_JOIN_ADDRESS="$here_ip:$shape_port"'), ("c:4", "partner_join")]
    assert port_problems(cover, *rewriters(harness_functions(old)))
    assert not port_problems(cover, *rewriters(harness_functions(new)))
    # pair-phone-choices: the name read after the mark.
    phone = [("p:1", "await_report 7 'holocall: choices with .+: Trade \\| Join' comms callhub"), ("p:2", "mark"),
             ("p:3", "name=$(since | grep -oE 'holocall: choices with .+: Trade' | tail -1)")]
    assert mark_problems(phone) and not mark_problems([phone[0], phone[2], phone[1]])


HAPPENED = ROOT / "tools/scenarios-happened.known"


def uncounted(folder=ROOT / "tools/scenarios"):
    """The scenarios that never count what they are about (`happened N WHAT`,
    in the file or the one it sources): a pass of theirs may have judged
    nothing."""
    out = set()
    for path in sorted(folder.glob("*.sh")):
        text, seen = path.read_text(), {path.name}
        while (more := re.search(r"^\s*(?:source|\.) tools/scenarios/(\S+\.sh)", text, re.M)) and more[1] not in seen and (folder / more[1]).exists():
            seen.add(more[1])
            text = re.sub(r"^\s*(?:source|\.) tools/scenarios/\S+", "", text, flags=re.M) + "\n" + (folder / more[1]).read_text()
        if not re.search(r"^ *happened ", text, re.M):
            out.add(path.stem)
    return out


def warn_uncounted():
    """A warning, no refusal: those the list does not hold (older than the
    rule; it only shrinks), and those it still holds though they count now."""
    known = {line for line in HAPPENED.read_text().split("\n") if line and not line.startswith("#")}
    now = uncounted()
    for name in sorted(now - known):
        print(f"tools/scenarios/{name}.sh: warning: a pass does not say that its subject happened: `happened N WHAT` (testing.md)", file=sys.stderr)
    for name in sorted(known - now):
        print(f"{HAPPENED.relative_to(ROOT)}: warning: {name} counts now, or is gone: take it out", file=sys.stderr)


def main() -> int:
    self_check()
    literals = set()
    for folder, pattern in (("peer", "*.cpp"), ("peer", "*.hpp"), ("tools/pilot", "*.go"), ("tools", "*.sh"), ("tools", "*.py")):
        for path in (ROOT / folder).rglob(pattern):
            if "scenarios" in path.parts:
                continue
            literals.update(re.findall(r"--[a-z0-9][a-z0-9-]*", path.read_text(errors="replace")))
    commands = set()
    for path in (ROOT / "scripts/tandem").rglob("*.reds"):
        for text in re.findall(r'"([a-z][a-z0-9-]*)[ "]', path.read_text()):
            commands.add(text)
    harness = (ROOT / "tools/scenario.sh").read_text() + (ROOT / "tools/peers.sh").read_text()
    helpers = set(re.findall(r"^\s*(\w+)\(\)\s*\{", harness, re.M))
    test_query = (ROOT / "scripts/tandem/TestQuery.reds").read_text()
    # Each `Equals(what, "X")`, and the routes to a family's own command
    # (`StrBeginsWith(command, "test query X")`, as corpses).
    queries = set(re.findall(r'Equals\(what, "([a-z]+)"\)', test_query))
    queries |= set(re.findall(r'StrBeginsWith\(command, "test query ([a-z]+)"\)', test_query))
    harness_vars = set(re.findall(r"(?:^|[\s;])(\w+)=", harness))
    globals_ = {name for line in harness.splitlines() if re.match(r"\w+=", line)
                for name in re.findall(r"(?:^|\s)(\w+)=", line)}
    problems = 0
    for path in sorted((ROOT / "tools/scenarios").glob("*.sh")):
        text = path.read_text()
        own = set(re.findall(r"^\s*(\w+)\(\)\s*\{", text, re.M))
        assigned = harness_vars | set(re.findall(r"(?:^|[\s;])(\w+)=", text))
        assigned |= set(re.findall(r"^\s*(?:p?query|await_p?value|await_changed|world_fact)\s+(\w+)\s", text, re.M))
        for names in re.findall(r"\bread\s+(?:-\w+\s+)*([\w ]+)", text):
            assigned |= set(names.split())
        assigned |= set(re.findall(r"\bfor\s+(\w+)\s+in\b", text))
        heredoc = None
        for number, line in code_lines(path):
            if heredoc:
                if line.strip() == heredoc:
                    heredoc = None
                continue
            if m := re.search(r"<<-?\s*['\"]?(\w+)['\"]?", line):
                heredoc = m.group(1)
            where = f"{path.relative_to(ROOT)}:{number}"
            words = line.split()
            if not words:
                continue
            first = words[0]
            plain = re.sub(r"'[^']*'|\"[^\"]*\"", " ", line)  # flags inside expected log lines are text
            if first in ("peer", "peer2", "play", "host_world") or "tandem-peer" in line:
                for flag in re.findall(r"(?<![\w-])(--[a-z0-9][a-z0-9-]*)", plain):
                    if flag not in literals:
                        print(f"{where}: {flag} is no flag of tandem-peer, the pilot or tools/", file=sys.stderr)
                        problems += 1
            if first in ("cmd", "pcmd") and len(words) > 1:
                word = words[1].strip("'\"")
                if re.fullmatch(r"[a-z][a-z0-9-]*", word) and word not in commands:
                    print(f"{where}: no script takes the command '{word}' (cmd {' '.join(words[1:3])})", file=sys.stderr)
                    problems += 1
            problems += check_queries(where, line, queries, assigned, globals_)
            # An unquoted ~ is the shell's home folder, no operator
            # (devices-billboard: "no operator '/home/…'", 2026-11-29).
            if first in ("expect_value", "expect_changed") and len(words) > 2 and words[2] == "~":
                print(f"{where}: {first}'s ~ unquoted is the home folder: write '~'", file=sys.stderr)
                problems += 1
            if re.fullmatch(r"[a-z_][a-z0-9_]*", first) and "=" not in first:
                if first not in helpers and first not in own and first not in SHELL and not line.lstrip().startswith(first + "="):
                    print(f"{where}: '{first}' is no helper of tools/scenario.sh", file=sys.stderr)
                    problems += 1
    problems += check_peer_flags()
    problems += check_grep_q([ROOT / p for p in PIPEFAIL_SCRIPTS] + sorted((ROOT / "tools/scenarios").glob("*.sh")))
    modes, added = mode_flags(), harness_flags()
    rewriting, handed = rewriters(harness_functions(harness))
    found = []
    for path in sorted((ROOT / "tools/scenarios").glob("*.sh")):
        lines = [(f"{path.relative_to(ROOT)}:{number}", line) for number, line in code_lines(path)]
        assigned = {}
        for _, line in lines:
            for name, value in re.findall(r"(?:^|[\s;])(\w+)=(\S.*)$", line):
                assigned.setdefault(name, []).append(value)
        found += mode_problems(lines, modes, added, assigned)
        found += port_problems(lines, rewriting, handed)
        found += mark_problems(lines)
    for problem in found:
        print(problem, file=sys.stderr)
    problems += len(found)
    warn_uncounted()
    if problems:
        print(f"scenarios-check: {problems} problem(s)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
