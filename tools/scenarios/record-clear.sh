# Does deleting four gangers kill the game or lose a reference? Up to CLEAR_ROUNDS rounds (20) at niwaki-plaza, with no session, hosted, or at the mock guest's puppet (CLEAR_AT: solo, host, puppet), one case a run (CLEAR_CASE): fire, four gangers firing at the target for CLEAR_FIGHT s (60) and deleted while they fire; still, armed with no target and deleted after CLEAR_STILL s (5); bare, spawned and deleted; stand, as fire but never deleted between rounds; then 10 s and a command; each round's strong counts and transfers; at the first command not taken the game is kept, its backtrace and process state taken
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
# - bare: deleted at once (no gun given, no fire);
# - stand: as fire, but spawned once and never deleted between rounds:
#   CLEAR_ROUNDS × CLEAR_FIGHT s of fire, a crash there with no clear in
#   it (the four deleted only after the last round's command).
# CLEAR_AT: solo (no session), host (hosted, no guest, at our V), puppet
# (hosted, the mock guest joined: at its puppet, `npc hostile puppets`;
# STAGING FAILED when the guest runs another release, its puppet never
# spawned or it left). The gangers' record is watched too
# (CLEAR_CHARACTER). Each round's transfers (tools/record-transfers.py on
# its readings: a strong reference moved for good between two guns at a
# flat sum, the race on the target's last-shot field) go in the verdict.
# Each round's line in $out/verdict.txt: the case, how many had our V as
# combat target in their last status (every 5 s), which guns fired in the
# last 6 readings (weak count changes with the strong count held), the
# armings, the Pulsar's counts, the clear's time and the thread that ran
# it. 10 s after the clear `god heal` must be taken; the first command not
# taken (at any step) stops the run with the game kept as it is (it ran
# 30 s past the fault on 12-24): `tools/game.sh bt` first, then its process
# (state, CPU over 2 s, threads), the seconds since the last clear, the
# engine's dumps so far (tools/game.sh crash-dumps; a later one: the
# harness's crash-evidence), then the failure. Run it by tools/scenario.sh record-clear (a sweep restarts a
# game).
rounds=${CLEAR_ROUNDS:-20}
fight=${CLEAR_FIGHT:-60}
still=${CLEAR_STILL:-5}
case_=${CLEAR_CASE:-fire}
arm=${CLEAR_ARM:-yes}
at_=${CLEAR_AT:-solo}
character=${CLEAR_CHARACTER:-Character.kab_tyger_claws_biker1_ranged1_saratoga_ma}
target=v
[ "$at_" = puppet ] && target=puppet
guns='Items.Preset_Pulsar_Neon - - -'
[ "$arm" = yes ] || guns='- - - -'
started=$(date +%s)
round=0
cleared=0
mkdir -p "$out"
case $case_ in fire | still | bare | stand) ;; *) fail "CLEAR_CASE: fire, still, bare or stand, not \"$case_\"" ;; esac
case $arm in yes | no) ;; *) fail "CLEAR_ARM: yes or no, not \"$arm\"" ;; esac
case $at_ in solo | host | puppet) ;; *) fail "CLEAR_AT: solo, host or puppet, not \"$at_\"" ;; esac
what="$case_, arm $arm, $at_"

# The mock guest in, its puppet spawned, as the release this game runs
# (record-drain's).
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
      echo "record-clear: the mock guest $(since | grep -aoE '\(player [0-9]+\) runs tandem [^,]+' | tail -1)" >>"$out/verdict.txt"
      return 0
    fi
    sleep 0.5
  done
  fail "STAGING FAILED: no puppet for the mock guest within 20 s of its join"
}

# The mock guest still in (at the puppet): else no target.
guest_here() {
  [ "$target" = puppet ] || return 0
  if since | has -aE '\] player [0-9]+ left'; then
    fail "STAGING FAILED: the mock guest left ($(since | grep -aE '\] player [0-9]+ left' | tail -1 | cut -c2-24)): no puppet to fire at"
  fi
}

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

# The engine's dumps written since the start, by the harness's own lookup
# (tools/game.sh crash-dumps: each fetched, a line each); none found so far
# is said as that.
keep_dumps() {
  local found
  found=$($game crash-dumps "$started" 2>/dev/null || true)
  if [ -z "$found" ]; then
    echo "record-clear: no engine dump found since the start (yet: the harness's crash-evidence looks again)" >>"$out/verdict.txt"
    return 0
  fi
  printf '%s\n' "$found" >"$out/crash-dumps.txt"
  local line
  while IFS= read -r line; do echo "record-clear: engine dump: $line"; done <<<"$found" >>"$out/verdict.txt"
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

# The strong counts of the last reading: their sum, then each record.
counts_now() {
  since | grep -aF 'record watch, ' | tail -1 | grep -oE '[^ ,]+: strong [0-9]+' |
    awk '{ sum += $3; each = each " " $1 $3 } END { printf "sum %d,%s", sum, each }'
}

# CLEAR_FIGHT s of fire: the holders read every 30 s, the Pulsar given
# back (CLEAR_ARM=yes) when its ganger changed to its own.
fight_for() {
  start=$SECONDS
  while ((SECONDS - start < fight)); do
    pause $((fight - (SECONDS - start) < 30 ? fight - (SECONDS - start) : 30)) # settle: 30 s between two readings of the holders (the watch logs every second)
    reads=$((reads + 1))
    take npc hostile weapons
    expect_count 'npc hostile weapons: [0-9]+ of [1-9][0-9]* standing' "$reads" 5
    line=$(since | grep -F 'npc hostile weapons: ' | tail -1)
    # As record-drain: the Pulsar back in a hand when its ganger changed.
    if [ "$arm" = yes ] && ((SECONDS - start < fight)) && ! grep -qF " ${guns%% *}" <<<"${line%%;*}"; then
      local was
      was=$(counts_now)
      take npc hostile arm "$guns"
      arms=$((arms + 1))
      expect_count 'npc hostile arm: [0-9]+ of [1-9] standing given:' "$arms" 5
      pause 2 # settle: the given gun spawned in the hand, read once
      echo "round $round: re-armed, strong counts before $was; 2 s after $(counts_now)" >>"$out/verdict.txt"
    fi
    take god heal
    heals=$((heals + 1))
    guest_here
  done
}

# The four turned to the target and told of it (at the puppet: its guest
# still in; no target is STAGING FAILED).
wake() {
  guest_here
  if [ "$target" = puppet ]; then
    take npc hostile wake puppets
  else
    take npc hostile wake
  fi
  sleep 0.5
  since | has -aE 'npc hostile wake: no target' &&
    fail "STAGING FAILED: npc hostile wake found no target (round $round)"
  expect_count 'npc hostile wake: [1-9] of [1-9] turned to ' 1 5
  pause 3 # settle: the first shots; the holders read, the round's readings judged from here
  reads=$((reads + 1))
  take npc hostile weapons
  expect_count 'npc hostile weapons: [0-9]+ of [1-9][0-9]* standing' "$reads" 5
}

# This round's transfers, from its readings (record-transfers.py); at the
# puppet, the shots the host announced at it so far, by gun (the mock
# guest's log: 0x18d0c3f45e is Items.Preset_Pulsar_Neon), a sign of hits
# that the shooter-record fix leaves (it writes no last-shot field).
transfers() {
  since | python3 tools/record-transfers.py --gun Items.Preset_Pulsar_Neon /dev/stdin
  if [ "$target" = puppet ]; then
    echo "; shots at the puppet so far, by weapon: $(grep -ao 'fires at us (weapon 0x[0-9a-f]*' "$peer_log" 2>/dev/null | sort | uniq -c | awk '{ printf "%s%s %s", sep, $1, $NF; sep = ", " }')"
  fi
}

# stand, a later round: the same four go on firing, woken again.
stand_round() {
  wake
  fight_for
  stand_end
}

# stand, a round's end: no clear; its line, 10 s, a command.
stand_end() {
  line=$(at_clear)
  echo "round $round ($what): at the round's end (no clear) $line, armed $arms time(s)" >>"$out/verdict.txt"
  note "round $round ($what): $line, armed $arms time(s), no clear"
  pause 10 # settle: as after a clear, with none
  echo "round $round: $(transfers | tr -d '\n')" >>"$out/verdict.txt"
  echo "round $round: strong counts at the round's start $base; spawned ${spawned:-(standing)}; armed ${armed:-(not armed)}; at its end $(counts_now)" >>"$out/verdict.txt"
  take god heal
  expect_count 'god heal: health full' $((heals + 1)) 5
  since >>"$out/run.log"
  round_judge
}

# The round's verdict (aa17b, 2026-12-24): fails when a watched record's
# strong count read under 2 (TweakDB holds each by id and by type) or over
# 1000 (freed memory reused: 06:03 read 2255047960 seven seconds before
# the "destroyed" warning); when, hosted, a gun's count after the clear is
# not what it was after the round before (a reference moved or lost; with
# no session our V's last-shot field moves one between guns, so solo only
# says it); when, with fire, the Pulsar or no other gun fired (weak counts
# still). The counts after the clear are kept for the next round.
round_judge() {
  local verdict
  since >"$out/round.log"
  verdict=$(
    python3 - "$out/round.log" "$out/after-clear.txt" "$at_" "$case_" <<'PY'
import re, sys
COUNT = re.compile(r"([\w.<>:]+): strong (\d+) weak (\d+)")
lines = open(sys.argv[1], errors="replace").read().splitlines()
at, case = sys.argv[3], sys.argv[4]
reads = [{n: (int(s), int(w)) for n, s, w in COUNT.findall(l)} for l in lines if "record watch" in l and "strong" in l]
bad = sorted({f"{n} {v[0]}" for r in reads for n, v in r.items() if v[0] < 2 or v[0] > 1000})
out, fail = [], False
if bad:
    out.append("a record destroyed: " + ", ".join(bad[:4]))
    fail = True
last = {n: v[0] for n, v in reads[-1].items()} if reads else {}
try:
    prev = {n: int(v) for n, v in (l.split() for l in open(sys.argv[2]).read().splitlines() if l.strip())}
except OSError:
    prev = None
if prev is not None and last:
    moved = {n: last[n] - prev[n] for n in prev if n in last and last[n] != prev[n]}
    if moved:
        what = ", ".join(f"{n} {d:+d}" for n, d in sorted(moved.items()))
        out.append(f"after the clear, not as after the round before: {what} (sum {sum(moved.values()):+d})")
        fail = fail or at != "solo"
if case in ("fire", "stand"):
    fired = set()
    for k in {n for r in reads for n in r}:
        n = sum(1 for a, b in zip(reads, reads[1:]) if k in a and k in b and a[k][1] != b[k][1] and a[k][0] == b[k][0])
        if n >= 2:
            fired.add(k)
    if "Items.Preset_Pulsar_Neon" not in fired or not (fired - {"Items.Preset_Pulsar_Neon"}):
        out.append("not both guns fired (weak counts: " + (" ".join(sorted(fired)) or "none") + ")")
        fail = True
with open(sys.argv[2], "w") as f:
    for n, v in sorted(last.items()):
        f.write(f"{n} {v}\n")
print(("FAIL: " if fail else "ok: ") + ("; ".join(out) or "counts whole, as after the round before, both guns fired"))
PY
  )
  # At the puppet: the shots the host announced at it this round (the mock
  # guest's log); under 20 in a round of fire, too few to say anything:
  # unmeasured (main, 2026-12-24).
  if [ "$target" = puppet ] && { [ "$case_" = fire ] || [ "$case_" = stand ]; }; then
    local shots before_shots
    shots=$(grep -ac 'fires at us (weapon ' "$peer_log" 2>/dev/null || true)
    before_shots=$(cat "$out/shots-so-far" 2>/dev/null || echo 0)
    echo "${shots:-0}" >"$out/shots-so-far"
    shots=$((${shots:-0} - before_shots))
    case $verdict in
    ok:*) ((shots >= 20)) || verdict="unmeasured: $shots shot(s) announced at the puppet this round (20 or more to judge); ${verdict#ok: }" ;;
    esac
    verdict="$verdict; $shots shot(s) at the puppet this round"
  fi
  echo "round $round, judged: $verdict" >>"$out/verdict.txt"
  note "round $round, judged: $verdict"
  case $verdict in
  FAIL:*) fail "round $round ($what): ${verdict#FAIL: } (the game kept)" ;;
  esac
}

# One round: spawned, staged by the case, the clear, 10 s, a command.
one_round() {
  local x n=0 start arms=0 line reads=0 heals=0 fresh=yes before='' base='' spawned='' armed=''
  mark
  base=$(counts_now)
  [ "$case_" = stand ] && ((round > 1)) && fresh=no
  [ "$fresh" = yes ] || {
    stand_round
    return 0
  }
  for x in -232.99 -230.49 -227.99 -224.49; do
    take teleport "$x 301.01 29.55 0"
    if [ "$target" = puppet ]; then
      take npc hostile puppets
    else
      take npc hostile
    fi
    n=$((n + 1))
    expect_count 'npc hostile: [^ ]+ spawning \(true\)' "$n" 10
  done
  # no ground: not read from the archives yet (task re:ground); V settled there in game ("teleport: settled at -233.49 304.51 29.55 after 1.0 s", 2026-12-24 04:46:47)
  take teleport "-233.49 304.51 29.55 0"
  pause 2 # settle: the new gangers attached before their cover stat changes and their guns (no line says it)
  spawned=$(counts_now)
  if [ "$case_" != bare ]; then
    take npc hostile open
    expect_count 'npc hostile open: [0-9]+ of [1-9][0-9]* test NPC\(s\) use no cover' 1 5
    if [ "$arm" = yes ]; then
      take npc hostile arm "$guns"
      arms=1
      expect_count 'npc hostile arm: [1-9] of [1-9] standing given:' 1 5
      pause 2 # settle: the given gun spawned in the hand, read once
      armed=$(counts_now)
    fi
  fi
  if [ "$case_" = fire ] || [ "$case_" = stand ]; then
    wake
    fight_for
  elif [ "$case_" = still ]; then
    pause "$still" # settle: armed, no target, no fire (no line marks it)
  fi
  [ "$case_" = stand ] && {
    stand_end
    return 0
  }
  line=$(at_clear)
  before=$(counts_now)
  take npc hostile clear
  cleared=$(date +%s)
  expect_count 'npc hostile clear: 4 test NPC\(s\) deleted' 1 5
  local at
  at=$(since | grep -F 'npc hostile clear: ' | tail -1 | sed -E 's/^\[[0-9-]+ ([0-9:.]+)\] \[[a-z ]+\] \[ *([0-9]+)\].*/\1 on thread \2/')
  echo "round $round ($what): at the clear $line, armed $arms time(s), cleared at $at" >>"$out/verdict.txt"
  note "round $round ($what): $line, armed $arms time(s), cleared at $at"
  pause 10 # settle: what the deletion frees (the run A death came within a second, no line)
  echo "round $round: $(transfers | tr -d '\n')" >>"$out/verdict.txt"
  echo "round $round: strong counts before the spawn $base; spawned $spawned; armed ${armed:-(not armed)}; before the clear $before; 10 s after $(counts_now)" >>"$out/verdict.txt"
  take god heal
  expect_count 'god heal: health full' $((heals + 1)) 5
  since >>"$out/run.log"
  round_judge
}

case $at_ in
solo) ensure off run_record=off ;;
host) ensure host run_record=off ;;
puppet)
  ensure host run_record=off
  guest_join
  ;;
esac
mark
take god on
at niwaki-plaza
take god heal
take god immortal
take record watch Items.Preset_Pulsar_Neon
take record watch "$character"
take npc hostile clear
for round in $(seq 1 "$rounds"); do
  one_round
done
echo "record-clear: rounds judged ok $(grep -c ', judged: ok' "$out/verdict.txt" || true), unmeasured $(grep -c ', judged: unmeasured' "$out/verdict.txt" || true) of $rounds" >>"$out/verdict.txt"
echo "record-clear, all rounds: $(python3 tools/record-transfers.py --gun Items.Preset_Pulsar_Neon "$out/run.log")" >>"$out/verdict.txt"
if [ "$case_" = stand ]; then
  take npc hostile clear
  echo "record-clear: stand over, the four deleted after round $rounds" >>"$out/verdict.txt"
fi
take god off
echo "record-clear: $rounds round(s) ($what), every command taken" >>"$out/verdict.txt"
note "record-clear: $rounds round(s) ($what), the game alive"
reject 'watchdog: game thread silent'
