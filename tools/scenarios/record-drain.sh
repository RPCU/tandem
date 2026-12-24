# Does a fight drain a gun's TweakDB record? Four hostile gangers in the open fire at our immortal V at niwaki-plaza for DRAIN_MIN minutes (10), first in a hosted session (no guest), then with no session; the record watch's strong counts of their guns, start, every minute and end, the slope and a verdict each
# shellcheck shell=bash disable=SC2317,SC2154
# The crash of 2026-12-23 20:52:56 (research re.md §13.406, "another
# path"): Items.Preset_Pulsar_Neon destroyed while TweakDB still held it,
# after 2.5 min of four gangers' fire at an immortal V, no guest. The record
# watch (testing.md, "The record watch"; test games only) logs the strong
# count of that record, V's default pistol and the guns the gangers hold
# (`npc hostile weapons` adds them). TweakDB holds each record for the
# whole game: a count that sinks is a release never taken. Flat: within
# the live guns' own references (one each a standing ganger may hold).
# Sinking with the session only: ours. Sinking in both: the engine's, or a
# hook of ours that runs without a session too (the hit wraps). A dead
# ganger is replaced; all are deleted at the end, or on a failure (trap).
# DRAIN_RECORD: another ganger (`npc hostile RECORD`), DRAIN_MIN: minutes.
# Long: 2 × DRAIN_MIN minutes and a game restart between the two runs.
allow_fallback "hit shown by twitch"
minutes=${DRAIN_MIN:-10}
who=${DRAIN_RECORD:-}
mkdir -p "$out"
# (The harness's own trap kept: mirrors_stop; relay_stop.)
trap 'cmd npc hostile clear >/dev/null 2>&1 || true; mirrors_stop; relay_stop' EXIT

# The four gangers where the crash had them, each spawned 12 m ahead of
# our V from its own spot, then V back at the plaza's middle.
spawn_gangers() {
  local count=$1 x
  for x in -232.99 -230.49 -227.99 -224.49; do
    ((count > 0)) || break
    cmd teleport "$x 301.01 29.55 0"
    if [ -n "$who" ]; then cmd npc hostile "$who"; else cmd npc hostile; fi
    expect 'npc hostile: .* spawning \(true\)' 10
    count=$((count - 1))
  done
  cmd teleport "$(spot niwaki-plaza)"
  pause 2 # settle: the new gangers attached before their cover stat changes (no line says it)
  cmd npc hostile open
  expect 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 5
}

# One run: LABEL. Its record watch lines go to $out/watch-LABEL.txt.
drain_run() {
  local label=$1 start minute standing line verdict
  cmd god on
  at niwaki-plaza
  cmd god heal
  cmd god immortal
  mark
  spawn_gangers 4
  expect "npc hostile: combat target our V" 30
  cmd npc hostile weapons
  expect 'npc hostile weapons: [1-9] of [1-9][0-9]* standing, holding:' 5
  line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
  note "$label: ${line#*npc hostile weapons: }"
  start=$SECONDS
  for ((minute = 1; minute <= minutes; minute++)); do
    pause $((minute * 60 - (SECONDS - start))) # settle: a minute of fire between two readings (the watch logs every second)
    line=$(since | grep -F 'record watch, ' | tail -1 || true)
    note "$label, minute $minute: ${line#*record watch, }"
    cmd npc hostile weapons
    expect 'npc hostile weapons: [0-9]+ of [1-9][0-9]* standing' 5
    standing=$(since | grep -oE 'npc hostile weapons: [0-9]+ of' | tail -1 | grep -oE '[0-9]+' || echo 4)
    if ((standing < 4)); then
      note "$label, minute $minute: $standing standing, $((4 - standing)) ganger(s) spawned again"
      spawn_gangers $((4 - standing))
      cmd teleport "$(spot niwaki-plaza)"
    fi
    cmd god heal
  done
  since | grep -E 'record watch(, |: a record)' >"$out/watch-$label.txt" || true
  verdict=$(
    python3 - "$out/watch-$label.txt" "$label" <<'PY'
import re, sys, datetime
rows = {}
warned = 0
for line in open(sys.argv[1], errors="replace"):
    m = re.match(r"^\[(\d+-\d+-\d+ [\d:.]+)\]", line)
    if not m:
        continue
    t = datetime.datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f").timestamp()
    warned += "no strong reference left" in line
    for name, strong in re.findall(r"([\w.<>:]+): strong (\d+)", line):
        rows.setdefault(name, []).append((t, int(strong)))
out = []
for name, pts in rows.items():
    if len(pts) < 30:
        out.append(f"{name}: {len(pts)} reading(s)")
        continue
    t0 = pts[0][0]
    xs = [(t - t0) / 60.0 for t, _ in pts]
    ys = [s for _, s in pts]
    n = len(xs)
    mx, my = sum(xs) / n, sum(ys) / n
    den = sum((x - mx) ** 2 for x in xs) or 1.0
    slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / den
    head = sorted(ys[:30])[15]
    tail = sorted(ys[-30:])[15]
    drop = head - tail
    # Flat: within the live guns' own references (4 gangers, one each).
    kind = "flat" if drop <= 4 and slope > -0.5 else f"SINKING by {-slope:.2f} per minute"
    out.append(f"{name}: start {head}, end {tail}, min {min(ys)}, slope {slope:+.3f}/min: {kind}")
print(f"{sys.argv[2]}: " + "; ".join(out) + f"; {warned} warning(s)")
PY
  )
  note "verdict, $verdict"
  happened "$(grep -c 'record watch, ' "$out/watch-$label.txt" || true)" "readings of the records under fire, $label"
  echo "$verdict" >>"$out/verdict.txt"
  cmd npc hostile clear
  cmd god off
}

ensure host run_record=off
drain_run session
ensure off run_record=off
drain_run "no session"
trap 'mirrors_stop; relay_stop' EXIT
case $(cat "$out/verdict.txt") in *SINKING* | *[1-9]\ warning*)
  fail "a record's strong count sank: $(tr '\n' ' ' <"$out/verdict.txt")"
  ;;
esac
reject 'watchdog: game thread silent'
