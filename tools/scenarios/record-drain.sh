# Does the evening's fight drain a gun's TweakDB record? Four hostile gangers with four different guns at niwaki-plaza spawned, firing at one target at once, killed (their guns dropped) and deleted, cycle after cycle for DRAIN_MIN minutes (15) in each of three parts: at our V hosted, at the mock guest's puppet, at our V with no session; every gun's strong count and their sum between cycles, and two results: the counts (ours, the game's own, no fall, not decided) and the crash
# shellcheck shell=bash disable=SC2317,SC2154
# The crash of 2026-12-23 20:52:56 (research re.md §13.406, "another
# path"): Items.Preset_Pulsar_Neon destroyed while TweakDB still held it,
# after minutes of four gangers' fire, a guest there for the first one.
# The candidate (unproven): a target's TargetShootComponent keeps a strong
# reference to the last shooter's gun record, rewritten whenever the gun
# differs, from AIWeapon.Fire on several NPCs at once, unlocked: two
# writers release one old record twice and the loser's new one never. The
# game writes it on V (HandleBeingShot); we write it on a guest's puppet
# too (Shots.reds TandemShouldHitAsPlayer). So each part's gangers hold
# different guns (`npc hostile arm`, DRAIN_GUNS: four records) and fire at
# one target: "v" hosted with no guest (the game's write), "puppet" at the
# mock guest's puppet (`npc hostile puppets`: the game's write and ours),
# "solo" at V with no session (the game's alone). Run it on a build that
# still has our write.
# The record watch (testing.md, "The record watch"; test games only) logs
# once a second the strong counts of the guns (watched before the first
# baseline), V's default pistol and what the gangers hold. TweakDB holds
# each record for the whole game: a count that moves for good is a
# reference released never taken, or taken never released.
# Cycles, again and again until DRAIN_MIN minutes have gone: "fire" (4
# spawned and armed, 2 min of fire, deleted), "kill" (30 s of fire, all
# killed, their guns 20 s on the ground, deleted), "long" (4 min of fire,
# deleted). After each deletion, 25 s with no ganger: the baseline.
# How many references a gun on the ground holds to its record is measured
# first (`calibrate`: one ganger killed with nobody firing), and taken off
# each baseline for the guns dropped so far. A count (strong or weak) falls:
# a baseline 2 or more under the first, a 30 s median 2 or more under it,
# or a "no strong reference left" warning; it rises: a baseline 2 or more
# above it (not judged without the calibration). The guns' sum tells a race (one falls as
# another rises, the sum holds) from an over-release (the sum falls). Each
# cycle's change is fitted per spawn, death and ganger-minute of fire, and
# averaged per cycle kind: a moving count's verdict names the kind that
# moved most, where the search for the fault begins.
# A single reading of a strong count at 0, or `none` after a number: moves.
# Not decided, never a pass: a watched record with fewer than 30 readings,
# a deletion without its baseline, a cycle read less than every 2 s, no
# calibration, the gangers' holdings all one gun, or the
# target's last-shot gun (`npc hostile weapons`, read each minute) not seen
# to change in every fire or long cycle.
# Results, also in $out/verdict.txt:
#   record-drain counts: ours (moved at the puppet, or at V hosted, and not
#     with no session), the game's own (moved with no session), no fall,
#     not decided.
#   record-drain crash: none, or the part it happened in and the minidump.
# A clean run does not show the crash gone (seen once in an evening).
# Evidence: $out/run-LABEL.txt (the counted lines, written after every
# cycle and each minute of fire: they survive a crash), and on a crash the
# game's minidump folder (REDEngine/ReportQueue, newer than the start) in
# $out/reportqueue/; the sweep takes every thread's stack.
# DRAIN_RECORD: another ganger (`npc hostile RECORD`, the V parts); DRAIN_MIN:
# minutes a part; DRAIN_GUNS: the guns (one only: a control, never decided);
# DRAIN_PARTS: some of "v puppet solo" (the rest not decided).
# Long: about 3 × (DRAIN_MIN + 3) minutes and a restart: run it by
# tools/sweep.sh --timeout 4500 record-drain.
allow_fallback "hit shown by twitch"
minutes=${DRAIN_MIN:-15}
who=${DRAIN_RECORD:-}
parts=${DRAIN_PARTS:-v puppet solo}
guns=${DRAIN_GUNS:-Items.Preset_Pulsar_Neon Items.Preset_Lexington_Default Items.Preset_Yukimura_Default Items.Preset_Overture_Kerry}
mkdir -p "$out"
started=$(date +%s)
label=''
target=v
crashed=''
counted='record watch|npc hostile (kill|clear|arm): |npc hostile: [^ ]+ spawning |npc hostile weapons: '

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

# The counts of part LABEL (its target TARGET: v or puppet): its status
# (moves, holds, unmeasured) in $out/status-LABEL, the cycle kind that
# moved most in $out/cycle-LABEL, its line appended to $out/verdict.txt.
judge() {
  local status worst line
  {
    read -r status
    read -r worst
    read -r line
  } < <(
    python3 - "$1" "$2" "$guns" "$out/drop-refs.txt" "$out/run-$1.txt" "$out/now-$1.txt" <<'PY'
import datetime, re, statistics, sys

label, target, guns, refs_file, paths = sys.argv[1], sys.argv[2], sys.argv[3].split(), sys.argv[4], sys.argv[5:]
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
reads, weak, named, events, warned, sums = {}, {}, set(), [], 0, []
zeros = {}  # a strong count read 0, or `none` after a number: its times
held, shot = set(), []
aim = r"our V last shot with (\S+)" if target == "v" else r"player \d+'s puppet last shot with (\S+)"
for t, line in rows:
    if "record watch, " in line or "record watch: a record" in line:
        warned += "no strong reference left" in line
        named.update(re.findall(r"([\w.<>:]+): (?:strong \d+|none)", line))
        for name in re.findall(r"([\w.<>:]+): none", line):
            if name in reads:
                zeros.setdefault(name, []).append(t)
        now = {}
        for name, strong, w in re.findall(r"([\w.<>:]+): strong (\d+) weak (\d+)", line):
            now[name] = strong
            if strong == "0":
                zeros.setdefault(name, []).append(t)
            reads.setdefault(name, []).append((t, int(strong)))
            weak.setdefault(name, []).append((t, int(w)))
        if all(g in now for g in guns):
            sums.append((t, sum(int(now[g]) for g in guns)))
    elif re.search(r"npc hostile: \S+ spawning \(true\)", line):
        events.append((t, "spawn", 1))
    elif m := re.search(r"npc hostile kill: (\d+) killed", line):
        events.append((t, "kill", int(m.group(1))))
    elif m := re.search(r"npc hostile clear: (\d+) test NPC", line):
        events.append((t, "clear", int(m.group(1))))
    elif m := re.search(r"npc hostile weapons: .*holding:([^;]*)", line):
        held.update(n for n in m.group(1).split() if n != "nothing")
        if a := re.search(aim, line):
            shot.append((t, a.group(1)))

# Cycles: from one deletion to the next; each one's spawns, deaths and
# ganger-minutes of fire (standing gangers × time).
clears = [t for t, kind, _ in events if kind == "clear"]
cycles, standing, last, cur = [], 0, None, None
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
# Its kind, as the scenario runs them: "calibrate" (one ganger, nobody
# firing, killed), "kill" (deaths), "long" (4 min of four gangers' fire, 16
# ganger-minutes) or "fire" (2 min, 8).
for c in cycles:
    c["kind"] = "calibrate" if c["spawn"] == 1 else "kill" if c["kill"] else "long" if c["fire"] >= 12 else "fire"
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


def dropped_before(t, name):
    """Guns of record NAME (all of them: None) dropped before t: the Nth
    standing ganger holds the Nth gun, the first N die."""
    n = 0
    for at, kind, k in events:
        if kind == "kill" and at < t:
            n += k if name is None else sum(1 for i in range(k) if guns[i % len(guns)] == name)
    return n


# The references one dropped gun holds to its record, measured: the
# calibration's gun (the first) killed with nobody firing, its count once
# the body is gone against the baseline before it spawned (a part with no
# calibration takes an earlier part's).
def calibrated(pts):
    """(references one dropped gun holds in this series, or None; text)."""
    for i, c in enumerate(cycles):
        if c["kind"] != "calibrate" or i + 1 >= len(clears):
            continue
        kill_at = next(t for t, kind, _ in events if kind == "kill" and clears[i] < t < clears[i + 1])
        before = [s for t, s in pts if kill_at - 8 <= t < kill_at]
        after = [s for t, s in pts if kill_at + 5 <= t < clears[i + 1]]
        base0 = baselines(pts)
        pre, gone = base0[i], base0[i + 1]
        if before and after and pre is not None and gone is not None:
            m = statistics.median
            return gone - pre, f"{pre:g} before the spawn, {m(before):g} held, {m(after):g} on the ground, {gone:g} once the body is gone: {gone - pre:+g} a dropped gun"
    return None, ""


# The references one dropped gun holds to its record (strong, weak),
# measured: the calibration's gun (the first) killed with nobody firing,
# its count once the body is gone against the baseline before it spawned
# (a part with no calibration takes an earlier part's).
drop_strong, text_strong = calibrated(reads.get(guns[0], []))
drop_weak, text_weak = calibrated(weak.get(guns[0], []))
if drop_strong is not None and drop_weak is not None:
    calibration = f"{guns[0]} dropped by one death with nobody firing: strong {text_strong}; weak {text_weak}"
    open(refs_file, "w").write(f"{drop_strong} {drop_weak}\n")
else:
    try:
        drop_strong, drop_weak = map(float, open(refs_file).read().split())
        calibration = f"a dropped gun strong {drop_strong:+g}, weak {drop_weak:+g} (an earlier part's calibration)"
    except (OSError, ValueError):
        drop_strong = drop_weak = None
        calibration = "a dropped gun's references not measured: rises not judged"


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


def judge(name, pts, record=None, drop_refs=None):
    """(falls, rises, holds or unmeasured; its text; mean change per kind)."""
    if len(pts) < MIN_READINGS:
        return "unmeasured", f"{name}: {len(pts)} reading(s), {MIN_READINGS} needed", {}
    base = baselines(pts)
    known = [(clears[i], b) for i, b in enumerate(base) if b is not None]
    lowest = min(s for _, s in pts)
    if len(known) < 2 or len(known) < len(clears):
        return "unmeasured", f"{name}: {len(known)} baseline(s) of {len(clears)} deletions (each cycle needs one before and after); lowest reading {lowest}", {}
    for a, b in zip(clears, clears[1:]):
        if sum(1 for t, _ in pts if a <= t < b) < 0.5 * (b - a):
            return "unmeasured", f"{name}: under one reading every 2 s between the deletions at +{a - clears[0]:.0f} s and +{b - clears[0]:.0f} s; lowest reading {lowest}", {}
    first = known[0][1]
    after = [s for t, s in pts if t >= clears[0]]
    medians = [statistics.median(after[i : i + 30]) for i in range(0, max(1, len(after) - 29))]
    low = min(medians)
    # Less what the guns on the ground hold (a dropped gun's references,
    # measured): an over-release a drop would have hidden still falls.
    ground = [0 if drop_refs is None else drop_refs * dropped_before(t, record) for t, _ in known]
    falls = known[-1][1] - ground[-1] <= first - FALL or low <= first - FALL
    # Not judged when how much a dropped gun holds is unknown.
    rises = drop_refs is not None and any(b - g >= first + FALL for (_, b), g in zip(known, ground))
    word = "falls" if falls else "rises" if rises else "holds"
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
        if c["kind"] != "calibrate":
            kinds.setdefault(c["kind"], []).append(b1 - b0)
    per = ", ".join(f"{k} {sum(v) / len(v):+.2f} ({len(v)})" for k, v in sorted(kinds.items()))
    if per:
        fit += f"; mean change per cycle: {per}"
    text = (
        f"{name}: {word.upper() if word != 'holds' else word}, baselines {' '.join(str(round(b)) for _, b in known)}, "
        f"lowest 30 s median {low:g}, lowest reading {lowest}, {len(pts)} readings{fit}"
    )
    return word, text, kinds


status, parts, blame, words = "holds", [], {}, {}
if not named:
    status = "unmeasured"
    parts.append("no record watch line")
parts.append(calibration)
for name in sorted(named):
    for series, key, title, refs in ((reads, name, name, drop_strong), (weak, name + " weak", name + " (weak)", drop_weak)):
        word, text, kinds = judge(title, series.get(name, []), name, refs)
        if series is weak and word == "unmeasured":
            continue  # its strong count's line says so
        words[key] = word
        parts.append(text)
        if word in ("falls", "rises") and kinds:
            worst = (min if word == "falls" else max)(kinds, key=lambda k: sum(kinds[k]) / len(kinds[k]))
            blame[worst] = blame.get(worst, 0) + 1
sword, stext, _ = judge(f"the sum of {len(guns)} guns", sums, None, drop_strong)
parts.append(stext)
gunwords = [words.get(g, "unmeasured") for g in guns]
for name, times in sorted(zeros.items()):
    parts.append(f"{name}: strong 0 or gone in {len(times)} reading(s), first at +{times[0] - (clears[0] if clears else times[0]):.0f} s")
moved = warned or zeros or any(w in ("falls", "rises") for w in words.values()) or sword in ("falls", "rises")
if moved:
    status = "moves"
    if "falls" in gunwords and "rises" in gunwords and sword == "holds":
        parts.append("a race: one gun's count fell as another's rose, their sum held")
    elif sword == "falls":
        parts.append("an over-release: the guns' sum fell")
    elif sword == "rises":
        parts.append("never released: the guns' sum rose past the guns dropped")
elif any(w == "unmeasured" for w in words.values()) or sword == "unmeasured" or not named:
    status = "unmeasured"
changes = sum(1 for (_, a), (_, b) in zip(shot, shot[1:]) if a != b and a != "none" and b != "none")
seen = sorted(set(g for _, g in shot) - {"none"})
# Seen rewritten in every cycle of minutes of fire (a kill cycle has one
# reading): from one reading to the next within it.
unseen = 0
for i, c in enumerate(cycles):
    if c["kind"] in ("fire", "long") and i + 1 < len(clears):
        mine = [g for t, g in shot if clears[i] < t < clears[i + 1] and g != "none"]
        unseen += not any(a != b for a, b in zip(mine, mine[1:]))
parts.append(f"held: {' '.join(sorted(held)) or 'nothing'}; the {'V' if target == 'v' else 'puppet'}'s last-shot gun read {len(shot)} times: {' '.join(seen) or 'none'}, changed between {changes} reading(s) (that it changes, not how often it is written)")
if status == "holds" and (drop_strong is None or drop_weak is None):
    status = "unmeasured"
    parts.append("no calibration: what the dropped guns hold could hide a fall")
if status == "holds" and (len(held) < 2 or changes < 1 or unseen):
    status = "unmeasured"
    parts.append(f"one gun only, or its record not seen rewritten ({unseen} cycle(s) of fire without a change): proves nothing")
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

# The cycle kind whose baselines moved most in part LABEL (judge's).
worst_cycle() {
  local kind
  kind=$(cat "$out/cycle-$1" 2>/dev/null || echo -)
  if [ -z "$kind" ] || [ "$kind" = - ]; then echo "no cycle kind standing out"; else echo "most in its \"$kind\" cycles"; fi
}

# The three parts as two results: the counts, and the crash.
concluded=''
conclude() {
  [ -z "$concluded" ] || return 0
  concluded=yes
  local v p s whose
  v=$(cat "$out/status-v" 2>/dev/null || echo unfinished)
  p=$(cat "$out/status-puppet" 2>/dev/null || echo unfinished)
  s=$(cat "$out/status-solo" 2>/dev/null || echo unfinished)
  if [ "$s" = moves ]; then
    whose="the game's own: a count moved with no session, $(worst_cycle solo) (at V hosted: $v, at the puppet: $p)"
  elif [ "$s" = holds ] && [ "$p" = moves ] && [ "$v" != moves ]; then
    whose="only with a session, at the guest's puppet: ours or the game's own write on a puppet (the same run on a build with branch record-refs' fix tells them apart), $(worst_cycle puppet) (at V hosted: $v)"
  elif [ "$s" = holds ] && [ "$v" = moves ]; then
    whose="only with a session, at V: a hook of ours that runs in a session, $(worst_cycle v) (at the puppet: $p)"
  elif [ "$v" = moves ] || [ "$p" = moves ]; then
    whose="not decided: a count moved in the session (at V: $v, at the puppet: $p), the part with no session $s"
  elif [ "$v $p $s" = "holds holds holds" ]; then
    whose="no fall in any part (says nothing of the crash: seen once in an evening)"
  else
    whose="not decided: a part measured too little (at V hosted: $v, at the puppet: $p, no session: $s)"
  fi
  echo "record-drain counts: $whose" | tee -a "$out/verdict.txt"
  if [ -n "$crashed" ]; then
    echo "record-drain crash: the game crashed or hung in the ${label:-last} part: $crashed" | tee -a "$out/verdict.txt"
  else
    echo "record-drain crash: none in $((($(date +%s) - started) / 60)) min" | tee -a "$out/verdict.txt"
  fi
  verdict="$v $p $s"
}

# On the way out (a pass, a failure, a crash): the counts judged as far as
# they went, the minidumps kept, the gangers gone. (The harness's own trap
# kept: mirrors_stop; relay_stop.)
leave() {
  if [ -n "$label" ]; then
    flush 2>/dev/null || true
    [ -f "$out/status-$label" ] || judge "$label" "$target" >/dev/null 2>&1 || true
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
# our V from its own spot, then V back on the plaza, clear of its info
# terminal (niwaki-plaza's own spot is against it: no ganger saw V,
# 2026-12-24 02:26), each given its own gun, turned to its target and told
# of it (they spawn with V's facing, their backs to it). At the puppet:
# hostile to the puppets only.
spawn_gangers() {
  local n=0 x
  local aim='our V'
  [ "$target" = puppet ] && aim="player [0-9]+'s puppet"
  targeted=$(since | grep -acE "npc hostile: combat target $aim" || true)
  for x in -232.99 -230.49 -227.99 -224.49; do
    cmd teleport "$x 301.01 29.55 0"
    if [ "$target" = puppet ]; then
      cmd npc hostile puppets
    elif [ -n "$who" ]; then
      cmd npc hostile "$who"
    else
      cmd npc hostile
    fi
    n=$((n + 1))
    expect_count 'npc hostile: [^ ]+ spawning \(true\)' "$n" 10
  done
  cmd teleport "-233.49 304.51 29.55 0"
  pause 2 # settle: the new gangers attached before their cover stat changes and their guns (no line says it)
  cmd npc hostile open
  expect 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 5
  cmd npc hostile arm "$guns"
  expect 'npc hostile arm: [1-9] of [1-9] standing given:' 5
  if [ "$target" = puppet ]; then
    cmd npc hostile wake puppets
  else
    cmd npc hostile wake
  fi
  expect 'npc hostile wake: [1-9] of [1-9] turned to ' 5
}

# The fight staged: a ganger has its target within 12 s of the wake (their
# status comes every 5 s; a line of this cycle's, past the count
# spawn_gangers took), else the spot or the staging is wrong, not the
# build: said at once.
staged() {
  local start=$SECONDS
  while ((SECONDS - start < 12)); do
    if (($(since | grep -acE "npc hostile: combat target $1" || true) > targeted)); then
      echo "  ok: npc hostile: combat target $1"
      return 0
    fi
    stalled && fail "game thread silent while staging the fight"
    sleep 0.5
  done
  fail "STAGING FAILED: no ganger took $1 as its combat target within 12 s of the wake (the spot or the staging, not the build)"
}

# The deletion that ends a cycle, and 25 s with no ganger: the baseline.
delete_gangers() {
  cmd npc hostile clear
  expect 'npc hostile clear: [0-9]+ test NPC\(s\) deleted' 5
  pause 25 # settle: the baseline window, 25 readings with no ganger standing
  close_cycle
}

# What they hold and the target's last-shot gun, in the log (the Nth
# reading of this cycle).
weapons() {
  cmd npc hostile weapons
  expect_count 'npc hostile weapons: [0-9]+ of [1-9][0-9]* standing' "$1" 5
}

# One cycle: KIND, seconds of fire, and whether all four die at the end.
cycle() {
  local kind=$1 fight=$2 kill=$3 start line reads=1 aim='our V'
  [ "$target" = puppet ] && aim="player [0-9]+'s puppet"
  note "$label: cycle $kind at minute $(((SECONDS - run_start) / 60))"
  spawn_gangers
  staged "$aim"
  pause 3 # settle: the guns given spawned in the hands
  weapons $reads
  line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
  note "$label: ${line#*npc hostile weapons: }"
  start=$SECONDS
  while ((SECONDS - start < fight)); do
    pause $((fight - (SECONDS - start) < 60 ? fight - (SECONDS - start) : 60)) # settle: a minute of fire between two readings (the watch logs every second)
    reads=$((reads + 1))
    weapons $reads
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

# How many references a dropped gun holds to its record: one ganger, hostile
# to no one here (no puppet), given the first gun, killed with nobody
# firing; its count before, held, on the ground, and once the body is gone
# (judge reads them).
calibrate() {
  cmd npc hostile puppets
  expect_count 'npc hostile: [^ ]+ spawning \(true\)' 1 10
  pause 2 # settle: the ganger attached before its gun (no line says it)
  cmd npc hostile arm "${guns%% *}"
  expect 'npc hostile arm: 1 of 1 standing given:' 5
  pause 10 # settle: the gun spawned in its hand, the count read held
  cmd npc hostile kill
  expect 'npc hostile kill: 1 killed' 5
  pause 15 # settle: the dropped gun on the ground, the count read
  delete_gangers
}

# One part: LABEL at TARGET (v or puppet), cycles until DRAIN_MIN minutes
# have gone; with no puppet, a calibration first.
drain_run() {
  local g
  label=$1 target=$2
  run_start=$SECONDS
  mark
  : >"$out/run-$label.txt"
  cmd god on
  at niwaki-plaza
  cmd god heal
  cmd god immortal
  for g in $guns; do cmd record watch "$g"; done
  delete_gangers # the first baseline, every gun watched
  [ "$target" = puppet ] || calibrate
  while ((SECONDS - run_start < minutes * 60)); do
    cycle fire 120 no
    ((SECONDS - run_start < minutes * 60)) || break
    cycle kill 30 yes
    ((SECONDS - run_start < minutes * 60)) || break
    cycle long 240 no
  done
  judge "$label" "$target"
  cmd god off
}

case " $parts " in *" v "*)
  ensure host
  drain_run v v
  ;;
esac
case " $parts " in *" puppet "*)
  ensure host
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
  expect 'joined \(player [0-9]+' 20
  drain_run puppet puppet
  ;;
esac
case " $parts " in *" solo "*)
  ensure off
  drain_run solo v
  ;;
esac
label=''
conclude
trap 'mirrors_stop; relay_stop' EXIT
case "$verdict" in
*moves*) fail "a gun record's strong count moved: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
"holds holds holds") ;;
*) fail "not decided: a part measured too little: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
esac
reject 'watchdog: game thread silent'
