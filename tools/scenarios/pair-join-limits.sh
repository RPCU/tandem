# Two games: "Join NAME" by the player's choice is held while the other fights, goes to the fast travel point near one who stands past guards (never beside it), is held again within 3 minutes, and lands beside one with nothing of that; the story's way (`regroup`) is not held
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# travel.md ("A join of the player's own choice"). The fight and the guards
# are said by the host's game (`presence pretend`: 4 a fight, 32 past guards), so the
# words on the wire and the rule are the real ones; what our own V's zone says
# in a real guarded area is read at the end (a note when none is streamed).
ensure host
partner_join
# Our V in the street outside the Kabuki bar, away from any fast travel point's
# marker; the partner's 690 m off, on one.
at "${HOST_AT:-barman-out}"
pat "${PARTNER_AT:-niwaki-plaza}"
pcmd regroup fresh
pmark

# In a fight: held, said, no move.
cmd presence pretend 4
expect 'presence: \(test\) our V said with flags 4' 5
pause 1 # settle: the flags reach the partner (no line of its says so)
pcmd regroup choose Nova
expect_partner 'coop notice: Nova is in a fight.*\[Travel-TheyFight\]' 10
expect_partner 'travel: our own choice to join Nova: held' 5
reject_partner 'travel: (joining Nova|arrived)'

# Past guards: near them, not beside them.
cmd presence pretend 32
pause 1 # settle: the flags reach the partner
pmark
pcmd regroup choose Nova
expect_partner 'travel: Nova stands past guards: to .*, [0-9]+ m from them' 10
expect_partner 'travel: arrived near Nova, who stands past guards' 90
expect_partner 'coop notice: Nova is in a guarded place.*\[Travel-Nearby\]' 10
reject_partner 'travel: arrived next to Nova'
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
gap=$(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }')
note "past guards: the partner's V landed $gap m from ours"
expect_value "$gap" '>=' 10
shotpair pair-join-limits-near

# Again at once: held, with the time left.
cmd presence pretend off
pause 1 # settle: the flags reach the partner
pmark
pcmd regroup choose Nova
expect_partner 'coop notice: You joined someone a moment ago.*\[Travel-Again\]' 10

# The 3 minutes over (forgotten): beside us.
pcmd regroup fresh
pmark
pcmd regroup choose Nova
expect_partner 'travel: arrived next to Nova' 90

# A real guarded area, as trespass-host finds it: what our V's zone says.
at '-907.84 1923.25 35.65'
if await "presence: our V's zone [34] " 15 >/dev/null; then
  note "our V's zone in a guarded area: $(since | grep -aoE "our V's zone [34]" | tail -1)"
else
  note "no guarded area counted our V there: the zone itself is still to be seen"
fi
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
