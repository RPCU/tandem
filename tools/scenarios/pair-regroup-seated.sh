# Two games: the partner's V seated on the Kabuki barman's stool ("[Sit] Hey.") accepts the host's offer to join: told to get up first, no teleport while seated; up the barman's way out, the join goes by itself, it lands beside the host out of any workspot and walks on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-23 00:10 (instances a and c)
# travel.md (a V held by a workspot waits to get up, TandemTravel.Seated,
# JoinWhenFree): teleported off the barman's stool, V stayed in the sit's
# workspot and scene and never walked (pair-vendors-apart 20:53 and 21:37,
# 2026-12-22); our own join teleported from the seat the same way (#1037).
# The seat as pair-vendors-apart takes it: our V far at HOST_AT
# (niwaki-plaza, 690 m from the bar: the partner's world leads there), the
# partner's V across the barman's 80 m gate on foot (pcross), at his counter
# (kabuki-barman), "[Sit] Hey.". Taken along by a quest's teleport of the
# host goes through the same Join (FollowAlong), but needs the host within
# 40 m of the seated V, inside the bar, where the host's world would lead
# the barman's scene: not this scenario.
# (The test roles name our host's V Victor, the partner's Alan.)
ensure host
at "${HOST_AT:-niwaki-plaza}"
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

# Our offer to join us, accepted seated: told to get up, no teleport.
pmark
cmd regroup offer
expect 'travel: offered everyone to join us \(offer [0-9]+, reason 1\)' 10
expect_partner 'travel: showing offer [0-9]+ of Victor' 15
pcmd regroup accept
expect_partner 'coop notice: .*\[Travel-GetUp\]' 10
expect_partner 'travel: the join of Victor waits for our V to get up \(in a workspot\)' 5
pause 5 # settle: the join must stay put while V sits (no line says it did not go)
reject_partner 'travel: (joining Victor (behind|by)|arrived next to Victor)'
pbusy why
[[ $why == *workspot* ]] || fail "the partner's V left its stool on its own while its join waited (${why:-free})"
shotpair pair-regroup-seated-waiting

# Up the barman's way out, as a player leaves: the join goes by itself.
partner_hub
[ -n "$hub" ] || fail "no hub of the barman's while the partner sits"
pick_option "$hub" "[Get up] Better get goin'."
expect_partner 'travel: arrived next to Victor' 60
expect_partner 'travel: screen restored' 10
pfree 15 "beside the host after its join"
# Beside us: within 10 m, out of the bar's 690 m.
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
gap=$(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }')
note "the partner's V landed $gap m from ours"
expect_value "$gap" '<=' 10
# And walks: 5 m on from where it landed, to a side the navmesh reaches.
pwalk_aside 5 "$theirs"
shotpair pair-regroup-seated-arrived
reject_partner 'degraded: fallback (menu stop left|screen not closed)'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
