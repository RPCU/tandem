# Two games: the partner's V seated on the Kabuki barman's stool ("[Sit] Hey.") when the host beside it is taken far (a quest's teleport): it goes along only once it is up, told to get up, never teleported from the seat; it lands beside the host out of any workspot and walks on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# travel.md (a V held by a workspot waits to get up, TandemTravel.Seated,
# JoinWhenFree; #1037): taken along goes through the same Join as an
# accepted offer (FollowAlong), tested for the offer by pair-regroup-seated
# only. The mock player sends no reason 3 (a quest's teleport of the host),
# hence two games. The seat as pair-regroup-seated takes it (our V far at
# HOST_AT, the partner's world leads the bar); then our V comes within the
# 40 m of NoteBeside (HOST_NEAR: the first spot of the list where our V
# settles, about 25 m from the stool) and is taken back to HOST_AT by
# `regroup jump` once its test teleport's 3 s are over. The partner's V
# must still sit when the jump comes: the host's world near the bar may
# lead the barman's scene (a failure to read, not to allow).
# (The host's V by any name: the lines below match whatever tools/game.sh
# names it.)
ensure host
at "${HOST_AT:-niwaki-plaza}"
far=$(spot "${HOST_AT:-niwaki-plaza}")
partner_join
# hub: the hub on the partner's choice widget, 15 tries 1 s apart ("" none).
partner_hub() {
  hub=''
  pmark
  for _ in $(seq 1 15); do
    pcmd test choice
    hub=$(pawait 'test choice: [1-9][0-9]* hub\(s\) up' 2 || true)
    [ -z "$hub" ] || break
    pause 1 # settle: his greeting before his talk choice (no line says when)
  done
}
# take_choice HUB: the partner's choice key (ChoiceApply: F, key code 33),
# pressed again while its hub stays HUB (a key lost before the game takes
# input after a landing; pair-vendors-apart), three presses at most.
take_choice() {
  local was=${1#*test choice: } now
  for _ in 1 2 3; do
    pgame key 33 >/dev/null
    pause 3 # settle: a taken choice puts its hub down (no line says when)
    pmark
    pcmd test choice
    now=$(pawait 'test choice: ' 3 || true)
    now=${now#*test choice: }
    [ "$now" = "$was" ] || return 0
    note "the partner's choice key was not taken (its hub unchanged: $was): pressed again"
  done
  fail "the partner's choice key was never taken on its hub ($was), three presses"
}
# pick_option HUB TEXT: the cursor moved to option TEXT by the mouse wheel
# from where it is (`test query selected`), then taken.
pick_option() {
  local hub=$1 text=$2 at sel=0 step=''
  at=$(grep -o '"[^"]*"' <<<"$hub" | grep -nxF "\"$text\"" | head -1 | cut -d: -f1)
  [ -n "$at" ] || fail "the barman's \"$text\" is not on his hub: ${hub#*test choice: }"
  at=$((at - 1))
  pquery sel selected
  [[ $sel =~ ^[0-9]+$ ]] || sel=0
  if ((at > sel)); then step="down $((at - sel))"; elif ((at < sel)); then step="up $((sel - at))"; fi
  # shellcheck disable=SC2086 # step is "DIRECTION N"
  [ -z "$step" ] || pgame wheel $step >/dev/null || fail "the partner's mouse wheel did not turn (tools/game.sh wheel)"
  pause 1 # settle: the cursor on the option
  take_choice "$hub"
}

# The barman's stool, as pair-vendors-apart takes it.
barman='scene 0xcd4694f369eaadd3 wat_kab_foodshop_02'
pmark
pat "${BARMAN_OUT:-barman-out}"
partner_leads 45
pquery on fact wat_kab_foodshop_02_default_on
[ "$on" != 0 ] || fail "the barman's default dialogue is off in the partner's save (wat_kab_foodshop_02_default_on = 0): no stool to sit on"
pcross "${BARMAN_OUT:-barman-out}" "${BARMAN_IN:-barman-in}" barman-out-2 barman-in-2
expect_partner "quest: a side character's conversation starts for our V \($barman, mixed, its quest options closed\)" 30
pat "${BARMAN_AT:-kabuki-barman}"
pause 2 # settle: the game takes input a second after a loading screen's landing (its HUD back; no line says when)
partner_hub
[ -n "$hub" ] || fail "no hub of the barman's on the partner"
has -F '"[Sit] Hey."' <<<"$hub" || fail "the barman's \"[Sit] Hey.\" is not offered: ${hub#*test choice: }"
take_choice "$hub"
# Its walk to the stool and the sit take a few seconds (3.4 s after the
# choice was taken, 23:20 2026-12-22): asked until it is in the workspot.
for _ in $(seq 1 12); do
  pbusy why
  [[ $why != *workspot* ]] || break
  sleep 1
done
[[ $why == *workspot* ]] || fail "the partner's V is not seated after \"[Sit] Hey.\" (${why:-free})"
note "the partner's V sits on the barman's stool ($why)"

# Our V within 40 m of the seated partner's (a spot of HOST_NEAR, "X Y Z
# YAW;X Y Z YAW…", where our V settles; untried spots about the bar by
# default), then taken far as by a quest.
IFS=';' read -r -a candidates <<<"${HOST_NEAR:--1165.63 1596.72 23.10 -164;-1170.05 1556.18 23.12 8;-1158.70 1612.00 23.00 -160}"
near=''
for candidate in "${candidates[@]}"; do
  if at "$candidate" try; then
    near=$candidate
    break
  fi
done
[ -n "$near" ] || fail "our V settled at none of the spots near the barman (HOST_NEAR: ${candidates[*]})"
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
gap=$(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }')
note "our V stands $gap m from the partner's seated V"
expect_value "$gap" '<' 40
pause 3 # settle: the test teleport's own move ends (TandemTravel.Expect, 3 s), or the jump reads as ours
pbusy why
[[ $why == *workspot* ]] || fail "the partner's V left its stool when our V came near (${why:-free}): the host's world took the bar?"
pmark
read -r fx fy fz _ <<<"$far"
cmd regroup jump "$fx" "$fy" "$fz"
expect 'travel: our V was taken [0-9]+ m with no travel of ours' 10
expect 'travel: (offered everyone to join us|our V taken far, behind its loading screen: offered to everyone) \(offer [0-9]+, reason 3\)' 10
expect_partner 'travel: the host was taken from beside us: going along' 10
expect_partner 'coop notice: .*\[Travel-GetUp\]' 10
expect_partner 'travel: the join of .+ waits for our V to get up \(in a workspot\)' 5
pause 5 # settle: the join must stay put while V sits (no line says it did not go)
reject_partner 'travel: (joining .+ (behind|by)|arrived next to )'
pbusy why
[[ $why == *workspot* ]] || fail "the partner's V left its stool on its own while it waited to go along (${why:-free})"
shotpair pair-along-seated-waiting

# Up the barman's way out, as a player leaves: it goes along by itself.
partner_hub
[ -n "$hub" ] || fail "no hub of the barman's while the partner sits"
pick_option "$hub" "[Get up] Better get goin'."
expect_partner 'travel: arrived next to ' 60
expect_partner 'travel: screen restored' 10
pfree 15 "beside the host after going along"
# Beside us at HOST_AT: within 10 m, out of the bar.
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
gap=$(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }')
note "the partner's V landed $gap m from ours"
expect_value "$gap" '<=' 10
# And walks: 5 m on from where it landed, to a side the navmesh reaches.
pwalk_aside 5 "$theirs"
shotpair pair-along-seated-arrived
reject_partner 'degraded: fallback (menu stop left|screen not closed)'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
