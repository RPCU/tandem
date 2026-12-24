# Does the evening's fight move a gun's TweakDB reference for good? Four hostile gangers at niwaki-plaza, one with Pulsar Neon and three with their own Saratoga Neon, firing at one target until 8 minutes had both guns firing (20 at most) in each of three parts, in this order: at our V with no session, at the mock guest's puppet, at our V hosted; the lasting transfers of a strong reference between two guns' records at a flat sum (tools/record-transfers.py), and two results: the races (the game's own, ours, none, not decided) and the crash
# shellcheck shell=bash disable=SC2317,SC2154
# The crash of 2026-12-23 20:52:56 (research re.md §13.406, "another
# path"): Items.Preset_Pulsar_Neon destroyed while TweakDB still held it,
# after minutes of four gangers' fire, a guest there for the first one.
# The candidate: a target's TargetShootComponent keeps a strong reference
# to the last shooter's gun record, rewritten whenever the gun differs,
# from AIWeapon.Fire on several NPCs at once, unlocked: two writers release
# one old record twice and the loser's new one never, a reference moved for
# good from one record to another (seen: 4 in 7.7 min at V hosted,
# 2026-12-24 04:27). The game writes it on V (HandleBeingShot); we write it
# on a guest's puppet too (Shots.reds TandemShouldHitAsPlayer). Each part's
# four gangers fire at one target, one with the first gun of DRAIN_GUNS
# and three with their own (`npc hostile arm` RECORD or `-`; `!RECORD`:
# every other weapon of its ganger taken, so that it has nothing to change
# back to, 20 times in 11 minutes before, 2026-12-24; given back when its
# ganger dropped it anyway, the re-armings in the verdict): "solo" at V with no
# session (the game's alone: first, so that a race in a session can be
# told from the game's own), "puppet" at the mock guest's puppet (`npc
# hostile puppets`: the game's write and ours; STAGING FAILED when the
# guest is another release, its puppet never spawned, or it left), "v" at
# V hosted with no guest.
# The record watch (testing.md, "The record watch"; test games only) logs
# once a second the strong and weak counts of the guns, V's default pistol
# and what the gangers hold. tools/record-transfers.py reads each stretch
# of fire: the target's last-shot field makes two records' counts flip
# between two states at a flat sum; a transfer is that pair of states
# shifted by one for good, the sum still flat, the losing record's weak
# count not lower (a ganger changing guns drops both). A part's result:
# races (one transfer or more), none (none in DRAIN_WATCH_MIN minutes
# watched, 8: at the rate seen, a 2 % chance), or unmeasured. One cycle a
# part: spawned, armed, woken, fire until DRAIN_WATCH_MIN minutes had both
# guns firing (DRAIN_MIN at most, 20), deleted; the
# baselines between (25 s with no ganger) are logged, not judged (dropped
# guns going when the game clears them and gangers changing guns move
# them).
# Results, also in $out/verdict.txt:
#   record-drain races: the game's own (a transfer with no session), only
#     in a session, none in any part, not decided.
#   record-drain crash: none, or the part it happened in and the engine's
#     dump (none found: said so).
# A clean run does not show the crash gone (seen once in an evening).
# Evidence: $out/run-LABEL.txt (the counted lines, written every 30 s of
# fire: they survive a crash), and on a crash the engine's dumps written
# since the start, listed in $out/crash-dumps.txt (tools/game.sh
# crash-dumps fetches each); the harness's fail keeps the rest
# (crash-evidence).
# DRAIN_RECORD: another ganger (`npc hostile RECORD`, the V parts);
# DRAIN_MIN: the most minutes of fire a part; DRAIN_GUNS: the four gangers' guns;
# DRAIN_PARTS: some of "solo puppet v", run in that order.
# Long: about 3 × (11 to DRAIN_MIN + 3) minutes and a restart: run it by
# tools/sweep.sh --timeout 3600 record-drain.
allow_fallback "hit shown by twitch"
minutes=${DRAIN_MIN:-20} # the longest: a part ends once watch_min minutes had both guns firing
who=${DRAIN_RECORD:-}
parts=${DRAIN_PARTS:-solo puppet v}
guns=${DRAIN_GUNS:-!Items.Preset_Pulsar_Neon - - -}
gun=${guns%% *} # the first gun given (its "!": every other weapon of its ganger taken)
gun=${gun#!}
# Watched minutes with no transfer for "none": at the rate seen at V
# hosted on 2026-12-24 (4 in 7.7 min), none in 8 is a 2 % chance.
watch_min=${DRAIN_WATCH_MIN:-8}
mkdir -p "$out"
started=$(date +%s)
# The harness's own exit trap (tools/scenario.sh): ours runs it too, and it
# is put back after the parts.
harness_exit=$(trap -p EXIT)
harness_exit=${harness_exit#"trap -- '"}
harness_exit=${harness_exit%"' EXIT"}
label=''
target=v
crashed=''
counted='record watch|npc hostile (kill|clear|arm|wake): |npc hostile: [^ ]+ spawning |npc hostile weapons: '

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

# The engine's dumps written since the start (a crash), by the harness's
# own lookup (tools/game.sh crash-dumps: each fetched, a line each).
keep_dumps() {
  local found
  found=$($game crash-dumps "$started" 2>/dev/null || true)
  [ -n "$found" ] || return 0
  printf '%s\n' "$found" >"$out/crash-dumps.txt"
  crashed="$(wc -l <<<"$found") engine dump(s) since the start: $(head -1 <<<"$found") (all: $out/crash-dumps.txt)"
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
    python3 - "$1" "$2" "$(tr -d '!-' <<<"$guns")" "$out/drop-refs.txt" "$out/run-$1.txt" "$out/now-$1.txt" <<'PY'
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
  # The baselines, information only: dropped guns going when the game
  # clears them and gangers changing guns move them (2026-12-24: FALLS for
  # a count never under its first). The part's result is its transfers.
  # The rule, fixed before the deciding runs (2026-12-24), not to be
  # changed after them. races: one transfer or more. none: no transfer,
  # watch_min minutes or more in which the armed gun and another both fired
  # (record-transfers.py's weak counts; main, 2026-12-24), and either
  # watch_min minutes watched (the field flipping) or the field left alone:
  # under one flip a minute of that fire (a ganger changing guns reads as
  # one; 204 in 9 min with the field written, 2026-12-24; a gun it held
  # from before is no flip). Anything else: unmeasured, never a pass.
  local races n watched fired flipped
  races=$(cat "$out/run-$1.txt" "$out/now-$1.txt" 2>/dev/null | python3 tools/record-transfers.py --gun "$gun" /dev/stdin)
  n=$(sed -n 's/^transfers \([0-9]*\) in .*/\1/p' <<<"$races")
  watched=$(sed -n 's/.* in \([0-9.]*\) min watched.*/\1/p' <<<"$races")
  fired=$(sed -n 's/.* \([0-9.]*\) min with two guns firing.*/\1/p' <<<"$races")
  flipped=$(sed -n 's/.* \([0-9]*\) flip(s).*/\1/p' <<<"$races")
  if [ "${n:-0}" -gt 0 ]; then
    status=races
  elif ! awk -v f="${fired:-0}" -v m="$watch_min" 'BEGIN { exit !(f >= m) }'; then
    status=unmeasured
    races="$races (under $watch_min min with both guns firing)"
  elif awk -v w="${watched:-0}" -v m="$watch_min" 'BEGIN { exit !(w >= m) }'; then
    status=none
  elif awk -v f="${fired:-0}" -v x="${flipped:-999}" 'BEGIN { exit !(x < f) }'; then
    status=none
    races="$races (the field left alone: under one flip a minute of two guns' fire)"
  else
    status=unmeasured
  fi
  echo "$1, baselines (not judged): ${line#*: }" >>"$out/verdict.txt"
  note "verdict, $1: $status: $races"
  echo "$1: $status: $races (at least $watch_min min watched for none)" >>"$out/verdict.txt"
  # A second sign, information only: the shots at the puppet the host
  # announced, by gun (0x18d0c3f45e Items.Preset_Pulsar_Neon, 0x1a6984430e
  # the gangers' own Saratoga); none at our V is logged.
  if [ "$1" = puppet ]; then
    echo "puppet: shots at the puppet announced, by weapon: $(grep -ao 'fires at us (weapon 0x[0-9a-f]*' "$peer_log" 2>/dev/null | sort | uniq -c | awk '{ printf "%s%s %s", sep, $1, $NF; sep = ", " }')" >>"$out/verdict.txt"
  fi
  echo "$status" >"$out/status-$1"
  echo "${races:-}" >"$out/races-$1"
  : "$worst"
}

# A part's transfers line, short (judge's).
races_of() {
  local r
  r=$(cat "$out/races-$1" 2>/dev/null || true)
  [ -n "$r" ] && echo "${r%%:*}" || echo "unfinished"
}

# The three parts as two results: the races, and the crash.
concluded=''
conclude() {
  [ -z "$concluded" ] || return 0
  concluded=yes
  local v p s whose each
  v=$(cat "$out/status-v" 2>/dev/null || echo unfinished)
  p=$(cat "$out/status-puppet" 2>/dev/null || echo unfinished)
  s=$(cat "$out/status-solo" 2>/dev/null || echo unfinished)
  each="no session: $s, $(races_of solo); at the puppet: $p, $(races_of puppet); at V hosted: $v, $(races_of v)"
  if [ "$s" = races ]; then
    whose="the game's own: a reference moved for good with no session ($each)"
  elif [ "$s" = none ] && { [ "$p" = races ] || [ "$v" = races ]; }; then
    whose="only in a session: a write of ours, or the game's own made more often in a session ($each)"
  elif [ "$s $p $v" = "none none none" ]; then
    whose="none in any part ($each)"
  elif [ "$p" = races ] || [ "$v" = races ]; then
    whose="not decided: a race in a session, the part with no session $s ($each)"
  else
    whose="not decided: a part watched too little ($each)"
  fi
  echo "record-drain races: $whose" | tee -a "$out/verdict.txt"
  if [ -n "$crashed" ]; then
    echo "record-drain crash: the game crashed or hung in the ${label:-last} part: $crashed" | tee -a "$out/verdict.txt"
  else
    echo "record-drain crash: none in $((($(date +%s) - started) / 60)) min" | tee -a "$out/verdict.txt"
  fi
}

# On the way out (a pass, a failure, a crash): the counts judged as far as
# they went, the engine's dumps listed, the gangers gone, then the
# harness's own trap.
leave() {
  if [ -n "$label" ]; then
    flush 2>/dev/null || true
    [ -f "$out/status-$label" ] || judge "$label" "$target" >/dev/null 2>&1 || true
  fi
  keep_dumps
  [ -n "$crashed" ] || $game healthy >/dev/null 2>&1 || crashed="the game no longer plays (no engine dump found since the start)"
  conclude
  # (In a subshell: a command not taken ends in fail, which exits.)
  [ -n "$crashed" ] || (cmd npc hostile clear) >/dev/null 2>&1 || true
  local step # (its steps are bare helpers: phase_report; early_stop; …)
  for step in ${harness_exit//;/ }; do "$step"; done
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
# 2026-12-24 02:26), armed (DRAIN_GUNS), turned to their target and told
# of it (they spawn with V's facing, their backs to it). At the puppet:
# hostile to the puppets only.
spawn_gangers() {
  local n=0 x
  guest_here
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
  # no ground: not read from the archives yet (task re:ground); V settled there in game ("teleport: settled at -233.49 304.51 29.55 after 1.0 s", 2026-12-24 04:46:47)
  cmd teleport "-233.49 304.51 29.55 0"
  pause 2 # settle: the new gangers attached before their cover stat changes and their guns (no line says it)
  cmd npc hostile open
  expect 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 5
  cmd npc hostile arm "$guns"
  expect 'npc hostile arm: [1-9] of [1-9] standing given:' 5
  # The control (2026-12-24): a minute armed with no target before the
  # wake, their weak counts read there (record-transfers.py: still, or the
  # firing sign proves nothing); a ganger that found a target is said.
  local before
  before=$(since | grep -acE 'npc hostile: combat target ' || true)
  pause 60 # settle: the control minute, the four armed with no target (no line ends it)
  echo "${label:-?}: control, combat target line(s) before the wake: $(($(since | grep -acE 'npc hostile: combat target ' || true) - before))" >>"$out/verdict.txt"
  if [ "$target" = puppet ]; then
    cmd npc hostile wake puppets
  else
    cmd npc hostile wake
  fi
  sleep 0.5
  since | has -aE 'npc hostile wake: no target' &&
    fail "STAGING FAILED: npc hostile wake found no target (no puppet body: the guest gone or its puppet never spawned)"
  expect 'npc hostile wake: [1-9] of [1-9] turned to ' 5
}

# The fight staged: a ganger has its target within 12 s of the wake (their
# status comes every 5 s; a line of this cycle's, past the count
# spawn_gangers took), else the spot or the staging is wrong, not the
# build: said at once. (Not the harness's `staged`.)
fight_staged() {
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
  local kind=$1 fight=$2 kill=$3 start line both reads=1 arms=1 aim='our V'
  [ "$target" = puppet ] && aim="player [0-9]+'s puppet"
  note "$label: cycle $kind at minute $(((SECONDS - run_start) / 60))"
  spawn_gangers
  fight_staged "$aim"
  pause 3 # settle: the guns given spawned in the hands
  weapons $reads
  line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
  note "$label: ${line#*npc hostile weapons: }"
  start=$SECONDS
  both=0
  # Until watch_min minutes had both guns firing (record-transfers.py on
  # the readings so far), fight seconds at most (main, 2026-12-24).
  while ((SECONDS - start < fight)) && ! awk -v b="$both" -v m="$watch_min" 'BEGIN { exit !(b >= m) }'; do
    pause $((fight - (SECONDS - start) < 30 ? fight - (SECONDS - start) : 30)) # settle: 30 s of fire between two readings of the holders (the watch logs every second)
    reads=$((reads + 1))
    weapons $reads
    guest_here
    # The first gun back in a hand when its ganger changed to its own:
    # three of one gun and one of another hit the target the most races
    # (2026-12-24).
    line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
    if ! grep -qF "holding:" <<<"$line" || ! grep -qF " $gun" <<<"${line%%;*}"; then
      cmd npc hostile arm "$guns"
      arms=$((arms + 1))
      expect_count 'npc hostile arm: [0-9]+ of [1-9] standing given:' "$arms" 5
      pause 3 # settle: the gun spawned in the hand
      reads=$((reads + 1))
      weapons $reads
    fi
    flush
    both=$(cat "$out/run-$label.txt" "$out/now-$label.txt" 2>/dev/null | python3 tools/record-transfers.py --gun "$gun" /dev/stdin | sed -n 's/.* \([0-9.]*\) min with two guns firing.*/\1/p')
    both=${both:-0}
    cmd god heal
    line=$(grep -F 'record watch, ' "$out/now-$label.txt" | tail -1 || true)
    note "$label, $kind: ${line#*record watch, }; $both min with both guns firing"
  done
  echo "$label: re-armings $((arms - 1)) (none wanted: the first gun's ganger left nothing else), $(since | grep -aoE '[0-9]+ other weapon\(s\) taken' | head -1 || echo 'no other weapon taken'), $(((SECONDS - start) / 60)) min of fire, $both min with both guns firing" >>"$out/verdict.txt"
  if [ "$kill" = yes ]; then
    cmd npc hostile kill
    expect 'npc hostile kill: [1-9] killed' 5
    pause 20 # settle: the dead gangers' guns on the ground before the bodies go
  fi
  delete_gangers
}

# The mock guest in, its puppet spawned, as the release this game runs (a
# stale tandem-peer of 0.3.0 joined, its puppet never spawned, and it left
# 3 s later: no target for the gangers, 2026-12-24 04:46).
guest_join() {
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
  expect 'joined \(player [0-9]+' 20
  local start=$SECONDS
  while ((SECONDS - start < 20)); do
    since | has -aE 'notice: .* runs tandem .*install the same release' &&
      fail "STAGING FAILED: the mock guest runs another release ($(since | grep -aoE 'runs tandem [^,]+, you run [^:]+' | head -1)): build/linux/peer/tandem-peer is stale"
    since | has -aE 'could not spawn a puppet for player' &&
      fail "STAGING FAILED: $(since | grep -aoE 'could not spawn a puppet for player .*' | head -1)"
    if since | has -aE 'puppet for player [0-9]+ is entity'; then
      echo "  ok: the guest's puppet spawned"
      echo "puppet: the mock guest $(since | grep -aoE '\(player [0-9]+\) runs tandem [^,]+' | tail -1)" >>"$out/verdict.txt"
      return 0
    fi
    sleep 0.5
  done
  fail "STAGING FAILED: no puppet for the mock guest within 20 s of its join"
}

# The mock guest still in (the puppet part): else no target.
guest_here() {
  [ "$target" = puppet ] || return 0
  if since | has -aE '\] player [0-9]+ left'; then
    fail "STAGING FAILED: the mock guest left ($(since | grep -aE '\] player [0-9]+ left' | tail -1 | cut -c2-24)): no puppet to fire at"
  fi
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
  for g in $guns; do [ "$g" = - ] || cmd record watch "${g#!}"; done
  delete_gangers # the first baseline, every gun watched
  cycle race $((minutes * 60)) no
  judge "$label" "$target"
  cmd god off
}

for part in $parts; do
  case $part in
  solo)
    ensure off run_record=off
    drain_run solo v
    ;;
  puppet)
    ensure host run_record=off
    guest_join
    drain_run puppet puppet
    ;;
  v)
    ensure host run_record=off
    drain_run v v
    ;;
  *) fail "DRAIN_PARTS: no part \"$part\" (solo, puppet, v)" ;;
  esac
done
label=''
conclude
if [ -n "$harness_exit" ]; then trap -- "$harness_exit" EXIT; else trap - EXIT; fi
# A part with fewer parts asked (DRAIN_PARTS) is judged on those it ran.
ran=''
for part in $parts; do ran="$ran $(cat "$out/status-$part" 2>/dev/null || echo unfinished)"; done
case "$ran" in
*races*) fail "a strong reference moved for good: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
*unmeasured* | *unfinished*) fail "not decided: a part watched too little: $(tr '\n' ' ' <"$out/verdict.txt")" ;;
esac
reject 'watchdog: game thread silent'
