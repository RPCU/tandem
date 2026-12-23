# Does the evening's fight drain a gun's TweakDB record? Four hostile gangers at niwaki-plaza spawned, firing at our immortal V, killed (their guns dropped) and deleted, cycle after cycle for DRAIN_MIN minutes (20), hosted then with no session; the record watch's strong counts between cycles, what each spawn, death and minute of fire changes, and two results: the counts (ours, the game's own, no fall, not decided) and the crash
# shellcheck shell=bash disable=SC2317,SC2154
# The crash of 2026-12-23 20:52:56 (research re.md §13.406, "another
# path"): Items.Preset_Pulsar_Neon destroyed while TweakDB still held it,
# after 2.5 min of four gangers' fire at an immortal V, no guest. The record
# watch (testing.md, "The record watch"; test games only) logs once a
# second the strong count of that record, V's default pistol and the guns
# the gangers hold (`npc hostile weapons` adds them). TweakDB holds each
# record for the whole game: a count that falls for good is a release
# never taken.
# Cycles, again and again until DRAIN_MIN minutes have gone: "fire" (4
# spawned, 2 min of fire, deleted), "kill" (4 spawned, 30 s of fire, all
# killed, their guns 20 s on the ground, deleted), "long" (4 spawned, 4 min
# of fire, deleted). After each deletion, 25 s with no ganger: the
# baseline. A baseline lower than the first by 2 or more, a 30 s median
# under it by 2 or more, or a "no strong reference left" warning: the
# count falls. Each cycle's baseline change is fitted against its spawns,
# deaths and ganger-minutes of fire (what each one costs), and averaged
# per cycle kind: a falling count's verdict names the kind that fell most,
# where the search for the fault begins.
# Results, also in $out/verdict.txt:
#   record-drain counts: ours (fell in the session only), the game's own or
#     a hook of ours that runs without a session (fell with no session), no
#     fall (both runs measured, none fell), not decided (a run with fewer
#     than 30 readings of a watched record, or fewer than 2 baselines).
#   record-drain crash: none, or the run it happened in and the minidump.
# A clean run does not show the crash gone (seen once in an evening); it
# passes only when both runs measured and nothing fell or crashed.
# Evidence: $out/run-LABEL.txt (the counted lines, written after every
# cycle and each minute of fire: they survive a crash), and on a crash the
# game's minidump folder (REDEngine/ReportQueue, newer than the start) in
# $out/reportqueue/; the sweep takes every thread's stack.
# DRAIN_RECORD: another ganger (`npc hostile RECORD`); DRAIN_MIN: minutes.
# Long: about 2 × (DRAIN_MIN + 3) minutes and a game restart between the
# two runs (a start takes up to 6): run it by
# tools/sweep.sh --timeout 4500 record-drain.
allow_fallback "hit shown by twitch"
minutes=${DRAIN_MIN:-20}
who=${DRAIN_RECORD:-}
mkdir -p "$out"
started=$(date +%s)
label=''
crashed=''
counted='record watch|npc hostile (kill|clear): |npc hostile: [^ ]+ spawning |npc hostile weapons: '

# This cycle's counted lines so far, in $out/now-LABEL.txt.
flush() {
  [ -n "$label" ] || return 0
  since | grep -aE "$counted" >"$out/now-$label.txt" || true
}
# The cycle's lines onto the run's, and a new mark for the next cycle.
close_cycle() {
  flush
  cat "$out/now-$label.txt" >>"$out/run-$label.txt"
  rm -f "$out/now-$label.txt"
  mark
}

# The minidumps the game wrote since the start (a crash), copied here.
keep_dumps() {
  local queue="$dir/../pfx/drive_c/users/steamuser/AppData/Local/REDEngine/ReportQueue"
  local new
  new=$(remote "cd '$queue' 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -newermt @$started -printf '%f\n'" 2>/dev/null || true)
  [ -n "$new" ] || return 0
  mkdir -p "$out/reportqueue"
  # shellcheck disable=SC2086
  remote "cd '$queue' && tar -cf - $new" 2>/dev/null | tar -xf - -C "$out/reportqueue" 2>/dev/null || true
  crashed="minidump $(tr '\n' ' ' <<<"$new")in $out/reportqueue"
}

# The counts of run LABEL: its status (falls, holds, unmeasured) in
# $out/status-LABEL, its line appended to $out/verdict.txt.
judge() {
  local status worst line
  {
    read -r status
    read -r worst
    read -r line
  } < <(python3 - "$1" "$out/run-$1.txt" "$out/now-$1.txt" <<'PY'
import datetime, re, statistics, sys

label, paths = sys.argv[1], sys.argv[2:]
TS = re.compile(r"^\[(\d+-\d+-\d+ \d+:\d+:\d+\.\d+)\]")
MIN_READINGS, FALL = 30, 2
rows = []  # (the run's file, then this cycle's: never the same line twice)
for path in paths:
    try:
        lines = open(path, errors="replace").read().splitlines()
    except OSError:
        continue
    for line in lines:
        m = TS.match(line)
        if m:
            t = datetime.datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f").timestamp()
            rows.append((t, line))
rows.sort(key=lambda r: r[0])
reads, named, events, warned = {}, set(), [], 0
for t, line in rows:
    if "record watch, " in line or "record watch: a record" in line:
        warned += "no strong reference left" in line
        named.update(re.findall(r"([\w.<>:]+): (?:strong \d+|none)", line))
        for name, strong in re.findall(r"([\w.<>:]+): strong (\d+)", line):
            reads.setdefault(name, []).append((t, int(strong)))
    elif re.search(r"npc hostile: \S+ spawning \(true\)", line):
        events.append((t, "spawn", 1))
    elif m := re.search(r"npc hostile kill: (\d+) killed", line):
        events.append((t, "kill", int(m.group(1))))
    elif m := re.search(r"npc hostile clear: (\d+) test NPC", line):
        events.append((t, "clear", int(m.group(1))))

# Cycles: from one deletion to the next; each one's spawns, deaths and
# ganger-minutes of fire (standing gangers × time).
clears = [t for t, kind, _ in events if kind == "clear"]
cycles, standing, last = [], 0, None
cur = None
for t, kind, n in events:
    if cur is not None and last is not None:
        cur["fire"] += standing * (t - last) / 60.0
    last = t
    if kind == "spawn":
        standing += n
        if cur is not None:
            cur["spawn"] += n
    elif kind == "kill":
        standing = max(0, standing - n)
        if cur is not None:
            cur["kill"] += n
    else:
        if cur is not None:
            cur["delete"] += n
            cycles.append(cur)
        standing = 0
        cur = {"spawn": 0, "kill": 0, "delete": 0, "fire": 0.0}
# Its kind, as the scenario runs them: "kill" (deaths), "long" (4 min of
# four gangers' fire, 16 ganger-minutes) or "fire" (2 min, 8).
for c in cycles:
    c["kind"] = "kill" if c["kill"] else "long" if c["fire"] >= 12 else "fire"
spawned = sum(c["spawn"] for c in cycles)
killed = sum(c["kill"] for c in cycles)
deleted = sum(c["delete"] for c in cycles)
fire = sum(c["fire"] for c in cycles)


def baselines(pts):
    """The median count from 5 s after each deletion to the next spawn."""
    out = []
    for c in clears:
        nxt = min([t for t, kind, _ in events if kind == "spawn" and t > c], default=float("inf"))
        window = [s for t, s in pts if c + 5 <= t < nxt]
        out.append(statistics.median(window) if len(window) >= 5 else None)
    return out


def solve(rows, ys):
    """Least squares by the normal equations; None when they are singular."""
    k = len(rows[0])
    a = [[sum(r[i] * r[j] for r in rows) for j in range(k)] + [sum(r[i] * y for r, y in zip(rows, ys))] for i in range(k)]
    for i in range(k):
        p = max(range(i, k), key=lambda r: abs(a[r][i]))
        if abs(a[p][i]) < 1e-9:
            return None
        a[i], a[p] = a[p], a[i]
        for r in range(k):
            if r != i:
                f = a[r][i] / a[i][i]
                a[r] = [x - f * y for x, y in zip(a[r], a[i])]
    return [a[i][k] / a[i][i] for i in range(k)]


status, parts, blame = "holds", [], {}
if not named:
    status = "unmeasured"
    parts.append("no record watch line")
for name in sorted(named):
    pts = reads.get(name, [])
    if len(pts) < MIN_READINGS:
        status = "unmeasured" if status != "falls" else status
        parts.append(f"{name}: {len(pts)} reading(s), {MIN_READINGS} needed")
        continue
    base = baselines(pts)
    known = [b for b in base if b is not None]
    if len(known) < 2:
        status = "unmeasured" if status != "falls" else status
        parts.append(f"{name}: {len(known)} baseline(s), 2 needed; min {min(s for _, s in pts)}")
        continue
    first = known[0]
    after = [s for t, s in pts if t >= clears[0]]
    medians = [statistics.median(after[i : i + 30]) for i in range(0, max(1, len(after) - 29))]
    low = min(medians)
    falls = known[-1] <= first - FALL or low <= first - FALL
    fit = ""
    pairs = [(c, base[i], base[i + 1]) for i, c in enumerate(cycles) if i + 1 < len(base)]
    pairs = [(c, b0, b1) for c, b0, b1 in pairs if b0 is not None and b1 is not None]
    if len(pairs) >= 3:
        coef = solve([[c["spawn"], c["kill"], c["fire"]] for c, _, _ in pairs], [b1 - b0 for _, b0, b1 in pairs])
        if coef:
            fit = f", {coef[0]:+.2f} per spawn and deletion, {coef[1]:+.2f} per death, {coef[2]:+.3f} per ganger-minute of fire"
        else:
            fit = ", cycles too alike to tell spawns, deaths and fire apart"
    kinds = {}
    for c, b0, b1 in pairs:
        kinds.setdefault(c["kind"], []).append(b1 - b0)
    per = ", ".join(f"{k} {sum(v) / len(v):+.2f} ({len(v)})" for k, v in sorted(kinds.items()))
    if per:
        fit += f"; mean change per cycle: {per}"
    if falls and kinds:
        worst = min(kinds, key=lambda k: sum(kinds[k]) / len(kinds[k]))
        blame[worst] = blame.get(worst, 0) + 1
    parts.append(
        f"{name}: {'FALLS' if falls else 'holds'}, baselines {' '.join(str(round(b)) for b in known)}, "
        f"lowest 30 s median {low:g}, {len(pts)} readings{fit}"
    )
    if falls:
        status = "falls"
if warned:
    status = "falls"
print(status)
print(max(blame, key=blame.get) if blame else "-")
print(
    f"{label}: {status}: " + "; ".join(parts)
    + f"; {warned} warning(s); {len(cycles)} cycle(s): {spawned} spawned, {killed} killed, {deleted} deleted, {fire:.1f} ganger-minute(s) of fire"
)
PY
  )
  status=${status:-unmeasured}
  note "verdict, ${line:-$1: no judge output}"
  echo "${line:-$1: no judge output}" >>"$out/verdict.txt"
  echo "$status" >"$out/status-$1"
  echo "${worst:--}" >"$out/cycle-$1"
}

# The cycle kind whose baselines fell most in run LABEL (judge's).
worst_cycle() {
  local kind
  kind=$(cat "$out/cycle-$1" 2>/dev/null || echo -)
  if [ -z "$kind" ] || [ "$kind" = - ]; then echo "no cycle kind standing out"; else echo "most in its \"$kind\" cycles"; fi
}

# Both runs as two results: the counts, and the crash.
concluded=''
conclude() {
  [ -z "$concluded" ] || return 0
  concluded=yes
  local s n whose
  s=$(cat "$out/status-session" 2>/dev/null || echo unfinished)
  n=$(cat "$out/status-no-session" 2>/dev/null || echo unfinished)
  if [ "$s" = falls ] && [ "$n" = holds ]; then
    whose="ours: a record fell in the session only, $(worst_cycle session)"
  elif [ "$n" = falls ]; then
    whose="the game's own, or a hook of ours that runs without a session: a record fell with no session, $(worst_cycle no-session) (session: $s)"
  elif [ "$s" = falls ]; then
    whose="not decided: a record fell in the session, the run with no session $n"
  elif [ "$s" = holds ] && [ "$n" = holds ]; then
    whose="no fall in either run (says nothing of the crash: seen once in an evening)"
  else
    whose="not decided: a run measured too little (session: $s, no session: $n)"
  fi
  echo "record-drain counts: $whose" | tee -a "$out/verdict.txt"
  if [ -n "$crashed" ]; then
    echo "record-drain crash: the game crashed or hung in the ${label:-last} run: $crashed" | tee -a "$out/verdict.txt"
  else
    echo "record-drain crash: none in $((($(date +%s) - started) / 60)) min" | tee -a "$out/verdict.txt"
  fi
  verdict_s=$s verdict_n=$n
}

# On the way out (a pass, a failure, a crash): the counts judged as far as
# they went, the minidumps kept, the gangers gone. (The harness's own trap
# kept: mirrors_stop; relay_stop.)
leave() {
  if [ -n "$label" ]; then
    flush 2>/dev/null || true
    [ -f "$out/status-$label" ] || judge "$label" >/dev/null 2>&1 || true
  fi
  keep_dumps
  [ -n "$crashed" ] || $game healthy >/dev/null 2>&1 || crashed="the game no longer plays (no minidump written)"
  conclude
  # (In a subshell: a command not taken ends in fail, which exits.)
  [ -n "$crashed" ] || (cmd npc hostile clear) >/dev/null 2>&1 || true
  mirrors_stop
  relay_stop
}
trap leave EXIT

# expect_count PATTERN N [SECS]: N lines of PATTERN since the mark.
expect_count() {
  local start=$SECONDS
  while ((SECONDS - start < ${3:-10})); do
    if (($(since | grep -acE "$1" || true) >= $2)); then
      echo "  ok: $1 ($2)"
      return 0
    fi
    stalled && fail "game thread silent while waiting for: $1"
    sleep 0.5
  done
  fail "fewer than $2 '$1' in the game log within ${3:-10} s"
}

# The four gangers where the crash had them, each spawned 12 m ahead of
# our V from its own spot, then V back at the plaza's middle.
spawn_gangers() {
  local n=0 x
  for x in -232.99 -230.49 -227.99 -224.49; do
    cmd teleport "$x 301.01 29.55 0"
    if [ -n "$who" ]; then cmd npc hostile "$who"; else cmd npc hostile; fi
    n=$((n + 1))
    expect_count 'npc hostile: [^ ]+ spawning \(true\)' "$n" 10
  done
  cmd teleport "$(spot niwaki-plaza)"
  pause 2 # settle: the new gangers attached before their cover stat changes (no line says it)
  cmd npc hostile open
  expect 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 5
}

# The deletion that ends a cycle, and 25 s with no ganger: the baseline.
delete_gangers() {
  cmd npc hostile clear
  expect 'npc hostile clear: [0-9]+ test NPC\(s\) deleted' 5
  pause 25 # settle: the baseline window, 25 readings with no ganger standing
  close_cycle
}

# One cycle: KIND, seconds of fire, and whether all four die at the end.
cycle() {
  local kind=$1 fight=$2 kill=$3 start line
  note "$label: cycle $kind at minute $(((SECONDS - run_start) / 60))"
  spawn_gangers
  expect "npc hostile: combat target our V" 30
  cmd npc hostile weapons
  expect 'npc hostile weapons: [1-9] of [1-9][0-9]* standing, holding:' 5
  line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
  note "$label: ${line#*npc hostile weapons: }"
  start=$SECONDS
  while ((SECONDS - start < fight)); do
    pause $((fight - (SECONDS - start) < 60 ? fight - (SECONDS - start) : 60)) # settle: a minute of fire between two readings (the watch logs every second)
    flush
    cmd god heal
    line=$(grep -F 'record watch, ' "$out/now-$label.txt" | tail -1 || true)
    note "$label, $kind: ${line#*record watch, }"
  done
  if [ "$kill" = yes ]; then
    cmd npc hostile kill
    expect 'npc hostile kill: [1-9] killed' 5
    pause 20 # settle: the dead gangers' guns on the ground before the bodies go
  fi
  delete_gangers
}

# One run: LABEL. Cycles until DRAIN_MIN minutes have gone.
drain_run() {
  label=$1
  run_start=$SECONDS
  mark
  : >"$out/run-$label.txt"
  cmd god on
  at niwaki-plaza
  cmd god heal
  cmd god immortal
  delete_gangers # the first baseline
  while ((SECONDS - run_start < minutes * 60)); do
    cycle fire 120 no
    ((SECONDS - run_start < minutes * 60)) || break
    cycle kill 30 yes
    ((SECONDS - run_start < minutes * 60)) || break
    cycle long 240 no
  done
  judge "$label"
  cmd god off
}

ensure host
drain_run session
ensure off
drain_run no-session
label=''
conclude
trap 'mirrors_stop; relay_stop' EXIT
case "$verdict_s $verdict_n" in
*falls*) fail "a record's strong count fell: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
"holds holds") ;;
*) fail "not decided: a run measured too little: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
esac
reject 'watchdog: game thread silent'
