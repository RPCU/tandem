# Does deleting four gangers kill the game? Up to CLEAR_ROUNDS rounds (20) with no session at niwaki-plaza, one case a run (CLEAR_CASE): fire, four gangers firing at our V for CLEAR_FIGHT s (60) and deleted while they fire; still, armed with no target and deleted after CLEAR_STILL s (5); bare, spawned and deleted; then 10 s and a command; at the first command not taken the game is kept, its backtrace and process state taken
# shellcheck shell=bash disable=SC2317,SC2154
# Run A of record-drain (2026-12-24 05:18, rc-041f 2bd1f750d) died at
# 05:34:25, just after "npc hostile clear: 4 test NPC(s) deleted" ended its
# part with no session (no log line after it). Its dump: thread 420, the
# engine's allocator handing out 0xFFFFFFFE as an 8-byte block (a handle's
# counter freed, then lowered twice more) in an audio raycast job: a
# handle released too often, earlier. The gangers were firing at the
# clear, their Pulsar given back 20 times (each `npc hostile arm` a new
# gun in a hand: Items.Preset_Pulsar_Neon's strong count 2 to 20). Each
# round stages as record-drain does: the four spawned, then by CLEAR_CASE
# - fire: no cover, armed (CLEAR_ARM=yes: Pulsar Neon to one, given back
#   every 30 s when its ganger changed to its own; no: their own guns),
#   woken, CLEAR_FIGHT s of fire, deleted while they fire;
# - still: no cover, armed (CLEAR_ARM), never woken (no target, no fire),
#   deleted after CLEAR_STILL s;
# - bare: deleted at once (no gun given, no fire).
# Each round's line in $out/verdict.txt: the case, how many had our V as
# combat target in their last status (every 5 s), which guns fired in the
# last 6 readings (weak count changes with the strong count held), the
# armings, the Pulsar's counts, the clear's time and the thread that ran
# it. 10 s after the clear `god heal` must be taken; the first command not
# taken (at any step) stops the run with the game kept as it is (it ran
# 30 s past the fault on 12-24): `tools/game.sh bt` first, then its process
# (state, CPU over 2 s, threads), the seconds since the last clear, the
# minidumps so far (a later one is in the instance's ReportQueue), then the
# failure. Run it by tools/scenario.sh record-clear (a sweep restarts a
# game).
rounds=${CLEAR_ROUNDS:-20}
fight=${CLEAR_FIGHT:-60}
still=${CLEAR_STILL:-5}
case_=${CLEAR_CASE:-fire}
arm=${CLEAR_ARM:-yes}
guns='Items.Preset_Pulsar_Neon - - -'
[ "$arm" = yes ] || guns='- - - -'
started=$(date +%s)
round=0
cleared=0
mkdir -p "$out"
case $case_ in fire | still | bare) ;; *) fail "CLEAR_CASE: fire, still or bare, not \"$case_\"" ;; esac
case $arm in yes | no) ;; *) fail "CLEAR_ARM: yes or no, not \"$arm\"" ;; esac
what="$case_, arm $arm"

# This game's process (the instance's mark, as tools/game.sh finds it):
# pid, state, CPU over 2 s, threads; and a crash reporter if one runs.
process_state() {
  remote "m=$(printf %q "$(dirname "$dir")") bash -s" <<'SH' 2>&1 || echo "process state: the game machine did not answer"
mine() { local p; for p in $(pgrep -f "$1"); do [ "$(tr "\0" "\n" <"/proc/$p/environ" 2>/dev/null | sed -n "s/^TANDEM_INSTANCE_ID=//p" | head -1)" = "$m" ] && echo "$p"; done; }
g=$(mine "^[A-Z]:.*Cyberpunk2077[.]exe" | head -1)
if [ -z "$g" ]; then echo "game: no process"; else
  echo "game: pid $g, $(ps -o stat=,etime=,nlwp= -p "$g" | xargs) (state, running for, threads)"
  top -b -n 2 -d 2 -p "$g" | tail -1 | awk '{ print "game: CPU " $9 "% over 2 s" }'
fi
r=$(mine "[C]rashReporter.exe" | head -1)
echo "crash reporter: ${r:-none}"
SH
}

# The first command not taken: the game kept, its state and backtraces.
died() {
  local since_clear
  since_clear=$(($(date +%s) - cleared))
  note "round $round: command not taken: $1"
  if $game bt >"$out/bt-run.txt" 2>&1; then
    cp "$cache/re/bt.txt" "$out/bt.txt" 2>/dev/null || true
  fi
  {
    date '+%T after the backtrace'
    process_state
  } >"$out/process.txt"
  ((cleared == 0)) && since_clear='no clear yet:'
  echo "record-clear: round $round ($what), not taken: $1, $since_clear s after the last clear; $(grep -m1 -F 'game:' "$out/process.txt" || echo 'no process line')" >>"$out/verdict.txt"
  grep -qi '6d407d' "$out/bt.txt" 2>/dev/null &&
    echo "record-clear: the fault at Cyberpunk2077.exe+0x6d407d again: read the heap now (tools/re), the game kept" >>"$out/verdict.txt"
  keep_dumps
  sed 's/^/  /' "$out/process.txt"
  fail "the game stopped taking commands at round $round of $rounds ($what), after: $1 (backtraces: $out/bt.txt; the game kept)"
}

# A command, or died.
take() { $game cmd "$*" >/dev/null || died "$*"; }

# The minidumps written since the start, kept.
keep_dumps() {
  local queue="$dir/../pfx/drive_c/users/steamuser/AppData/Local/REDEngine/ReportQueue"
  local new
  new=$(remote "cd '$queue' 2>/dev/null && find . -mindepth 1 -maxdepth 1 -type d -newermt @$started -printf '%f\n'" 2>/dev/null || true)
  [ -n "$new" ] || return 0
  mkdir -p "$out/reportqueue"
  # shellcheck disable=SC2086
  remote "cd '$queue' && tar -cf - $new" 2>/dev/null | tar -xf - -C "$out/reportqueue" 2>/dev/null || true
  echo "record-clear: minidump $(tr '\n' ' ' <<<"$new")in $out/reportqueue" >>"$out/verdict.txt"
}

# expect_count PATTERN N [SECS]: N lines of PATTERN since the mark.
expect_count() {
  local start=$SECONDS
  while ((SECONDS - start < ${3:-10})); do
    if (($(since | grep -acE "$1" || true) >= $2)); then
      return 0
    fi
    stalled && fail "game thread silent while waiting for: $1"
    sleep 0.5
  done
  $game cmd "god heal" >/dev/null || died "(waiting for: $1)"
  fail "fewer than $2 '$1' in the game log within ${3:-10} s (round $round)"
}

# At the clear: gangers with our V as combat target in their last status,
# the guns that fired in the last 6 readings, the Pulsar's counts.
at_clear() {
  since >"$out/at-clear.log"
  python3 - "$out/at-clear.log" <<'PY'
import re, sys
lines = open(sys.argv[1], errors="replace").read().splitlines()
targets = [l for l in lines if "npc hostile: combat target " in l][-4:]
aimed = sum(1 for l in targets if "combat target our V" in l)
reads = [dict((n, (int(s), int(w))) for n, s, w in re.findall(r"([\w.<>:]+): strong (\d+) weak (\d+)", l)) for l in lines if "record watch, " in l][-7:]
fired = sorted(k for k in (set.intersection(*(set(r) for r in reads)) if reads else set())
               if sum(1 for a, b in zip(reads, reads[1:]) if a[k][1] != b[k][1] and a[k][0] == b[k][0]) >= 1)
p = reads[-1].get("Items.Preset_Pulsar_Neon") if reads else None
guns = " ".join(n.split(".")[-1] for n in fired) or "none"
pulsar = "strong %d weak %d" % p if p else "unread"
print("%d of %d with our V as combat target (last status), firing in the last 6 readings: %s, Pulsar %s" % (aimed, len(targets), guns, pulsar))
PY
}

# One round: spawned, staged by the case, the clear, 10 s, a command.
one_round() {
  local x n=0 start arms=0 line reads=0 heals=0
  mark
  for x in -232.99 -230.49 -227.99 -224.49; do
    take teleport "$x 301.01 29.55 0"
    take npc hostile
    n=$((n + 1))
    expect_count 'npc hostile: [^ ]+ spawning \(true\)' "$n" 10
  done
  # no ground: not read from the archives yet (task re:ground); V settled there in game ("teleport: settled at -233.49 304.51 29.55 after 1.0 s", 2026-12-24 04:46:47)
  take teleport "-233.49 304.51 29.55 0"
  pause 2 # settle: the new gangers attached before their cover stat changes and their guns (no line says it)
  if [ "$case_" != bare ]; then
    take npc hostile open
    expect_count 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 1 5
    if [ "$arm" = yes ]; then
      take npc hostile arm "$guns"
      arms=1
      expect_count 'npc hostile arm: [1-9] of [1-9] standing given:' 1 5
    fi
  fi
  if [ "$case_" = fire ]; then
    take npc hostile wake
    expect_count 'npc hostile wake: [1-9] of [1-9] turned to ' 1 5
    start=$SECONDS
    while ((SECONDS - start < fight)); do
      pause $((fight - (SECONDS - start) < 30 ? fight - (SECONDS - start) : 30)) # settle: 30 s between two readings of the holders (the watch logs every second)
      reads=$((reads + 1))
      take npc hostile weapons
      expect_count 'npc hostile weapons: [0-9]+ of [1-9][0-9]* standing' "$reads" 5
      line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
      # As record-drain: the Pulsar back in a hand when its ganger changed.
      if [ "$arm" = yes ] && ((SECONDS - start < fight)) && ! grep -qF " ${guns%% *}" <<<"${line%%;*}"; then
        take npc hostile arm "$guns"
        arms=$((arms + 1))
        expect_count 'npc hostile arm: [0-9]+ of [1-9] standing given:' "$arms" 5
      fi
      take god heal
      heals=$((heals + 1))
    done
  elif [ "$case_" = still ]; then
    pause "$still" # settle: armed, no target, no fire (no line marks it)
  fi
  line=$(at_clear)
  take npc hostile clear
  cleared=$(date +%s)
  expect_count 'npc hostile clear: 4 test NPC\(s\) deleted' 1 5
  local at
  at=$(since | grep -F 'npc hostile clear: ' | tail -1 | sed -E 's/^\[[0-9-]+ ([0-9:.]+)\] \[[a-z ]+\] \[ *([0-9]+)\].*/\1 on thread \2/')
  echo "round $round ($what): at the clear $line, armed $arms time(s), cleared at $at" >>"$out/verdict.txt"
  note "round $round ($what): $line, armed $arms time(s), cleared at $at"
  pause 10 # settle: what the deletion frees (the run A death came within a second, no line)
  take god heal
  expect_count 'god heal: health full' $((heals + 1)) 5
  since >>"$out/run.log"
}

ensure off run_record=off
mark
take god on
at niwaki-plaza
take god heal
take god immortal
take record watch Items.Preset_Pulsar_Neon
take npc hostile clear
for round in $(seq 1 "$rounds"); do
  one_round
done
take god off
echo "record-clear: $rounds round(s) ($what), every command taken" >>"$out/verdict.txt"
note "record-clear: $rounds round(s) ($what), the game alive"
reject 'watchdog: game thread silent'
