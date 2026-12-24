#!/usr/bin/env bash
# tools/run-queue.py on worktrees whose scenario.sh only writes down when it
# ran and on what: order, starts saved, pairs, refusals, a crashed game held.
set -euo pipefail
cd "$(dirname "$0")/.."
tool=$PWD/tools/run-queue.py
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
export BOX=$box GIT_CONFIG_GLOBAL=/dev/null
fail() {
  echo "tools_run_queue: $1"
  cat "$box/said" "$box/ran" 2>/dev/null || true
  exit 1
}
tree() { # NAME DLL MOCK
  mkdir -p "$box/$1"/{tools/scenarios,build/windows/plugin,build/linux/peer}
  printf 'x\0000.5.0+%s\000' "$2" >"$box/$1/build/windows/plugin/tandem.dll"
  printf '#!/bin/sh\n# 0.5.0+%s\n' "$3" >"$box/$1/build/linux/peer/tandem-peer"
  chmod +x "$box/$1/build/linux/peer/tandem-peer"
  cat >"$box/$1/tools/scenario.sh" <<'S'
#!/usr/bin/env bash
echo "$1 ${PWD##*/} $TANDEM_INSTANCE ${TANDEM_PARTNER:--} ${EXTRA:--}${TANDEM_STEAM_GAME:+ STEAM}" >>"$BOX/ran"
sleep "$(sed -n 's/^# lasts //p' "tools/scenarios/$1.sh")"
echo "== $1: a crash of the partner is seen"
! grep -q '^# killed' "tools/scenarios/$1.sh" || exit 137
grep -q '^# crashes' "tools/scenarios/$1.sh" || exit 0
echo '  FAIL: the game no longer plays at the end'
exit 1
S
  chmod +x "$box/$1/tools/scenario.sh"
  (cd "$box/$1" && git init -q .)
}
scenario() { # TREE NAME SECONDS [LINE...]
  {
    printf '# lasts %s\n' "$3" "${@:4}" | sed 's/^# lasts \(# .*\)/\1/'
    echo '  peer join'
  } >"$box/$1/tools/scenarios/$2.sh"
}
tree one 1111111 1111111
tree two 2222222 2222222
tree stale 1111111 2222222
for t in one two; do
  for s in s1 s2 s3; do scenario $t $s 0.6; done
  scenario $t p1 0.6 '# needs two games'
done
scenario stale s1 0
scenario one dies 0.2 '# crashes'
scenario one killed 0.2 '# killed'
scenario one pdies 0.2 '# needs two games' '# crashes'
run() {
  rm -rf "$box/ran" "$box"/q.*
  "$tool" "$box/q" >"$box/said" 2>&1 || true
}
line() { grep -n "^$1" "$box/ran" | cut -d: -f1 | sed -n 1p; }

# One game: its worktree's runs first, one start less.
cat >"$box/q" <<Q
a $box/one s1
a $box/two s1
a $box/one s2 EXTRA=yes # a note
Q
run
[ "$(cut -d' ' -f1,2 "$box/ran" | tr '\n' ' ')" = 's1 one s2 one s1 two ' ] || fail 'the order that saves a start'
grep -q '^s2 one a - yes$' "$box/ran" || fail 'KEY=VALUE did not reach the run'

# Nothing crosses ---, a pair gets both games, two singles run side by side.
cat >"$box/q" <<Q
pair $box/one p1
any $box/one s1
any $box/one s2
---
any $box/one s3
Q
run
grep -q '^p1 one a c -$' "$box/ran" || fail 'the pair without its partner'
[ "$(line p1) $(line s3)" = '1 4' ] || fail 'the order over ---'
[ "$(grep -cE '^s[12] one a' "$box/ran")" = 1 ] || fail 's1 and s2 on one game'

# Refused before a game is taken, the rest runs.
cat >"$box/q" <<Q
any $box/stale s1
any $box/one nothere
any $box/one p1
any $box/none s1
a $box/one
any $box/one s2 TANDEM_INSTANCE=main TANDEM_STEAM_GAME=1
any $box/one s1
Q
TANDEM_STEAM_GAME=1 run
[ "$(cat "$box/ran")" = 's1 one a - -' ] || fail 'a run that was not ready took a game'
for words in 'another core than its DLL' 'no scenario nothere' 'needs two games' 'no worktree' 'line 5' "line 6: TANDEM_INSTANCE, TANDEM_STEAM_GAME is the queue's"; do
  grep -q "$words" "$box/said" || fail "not said: $words"
done

for games in main a,main a,c,b a,a; do
  if "$tool" "$box/q" --games "$games" >"$box/said" 2>&1; then fail "--games $games was taken"; fi
done

# A run that ended without a word: held too. A pair that died: both games.
echo "a $box/one killed" >"$box/q"
rm -rf "$box"/q.*
"$tool" "$box/q" --stay >"$box/said" 2>&1 &
queue=$!
for _ in $(seq 1 100); do ! grep -q 'HELD a' "$box/said" || break && sleep 0.1; done
grep -q 'HELD a.*without a FAIL line' "$box/said" || fail 'a run killed was not held'
touch "$box/q.release-a"
echo "pair $box/one pdies" >>"$box/q"
for _ in $(seq 1 100); do ! grep -q 'HELD a+c' "$box/said" || break && sleep 0.1; done
grep -q 'HELD a+c.*q.release-a .*q.release-c' "$box/said" || fail 'both games of a pair, and how to go on'
touch "$box/q.stop"
wait $queue || true

# A game that died is held until released; the other goes on.
cat >"$box/q" <<Q
a $box/one dies
---
a $box/one s1
c $box/one s2
Q
rm -rf "$box/ran" "$box"/q.*
"$tool" "$box/q" >"$box/said" 2>&1 &
queue=$!
for _ in $(seq 1 100); do
  ! grep -q '^s2' "$box/ran" 2>/dev/null || break
  sleep 0.1
done
sleep 1.5
if grep -q '^s1' "$box/ran"; then fail 'the dead game was used again'; fi
grep -q 'HELD a' "$box/said" || fail 'the hold was not said'
touch "$box/q.release-a"
wait $queue || true
grep -q '^s1 one a' "$box/ran" || fail 'released, and not used'
grep -qE '1 FAIL, 2 PASS|2 PASS, 1 FAIL' "$box/said" || fail 'the verdicts'

# Started again: only what is new runs.
echo "a $box/one s1" >>"$box/q"
rm "$box/ran"
"$tool" "$box/q" >"$box/said" 2>&1 || fail 'a queue whose runs passed says it failed'
[ "$(cat "$box/ran")" = 's1 one a - -' ] || fail 'what had run was run again'
echo 'tools_run_queue: passed'
