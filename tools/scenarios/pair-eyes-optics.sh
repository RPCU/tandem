# Two games, our own look through a partner's optics: the frame says whose eyes, the partner's V turns the picture to an enemy ours does not face, its scanner and a hack find it there, the look holds while the scanner is up and eases back to ours 3 s after
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# remote-views.md, "Our own look through their eyes". To look at, the pictures
# that end in -partner (what the one who looks sees):
#   eyes-optics-frame  a mark in each corner, "NAME'S EYES" at the top with its
#                      own key under it, over nothing the game draws
#   eyes-optics-left   the same, the picture turned to the enemy, ours is not
#   eyes-optics-back   our view again, the frame still up
#   eyes-optics-gone   the partner's own eyes, no frame
allow_fallback "hit shown by twitch"
ensure host
at test-field
partner_join
cmd god on
pcmd god on
cmd police off
pat "$(spot test-field | awk '{ print $1 + 7, $2 - 4, $3, $4 }')"
expect 'comms: link with [^ ]+: [0-2] -> 3' 20
# An enemy 12 m ahead, then our V turned a quarter to its left: it is on our
# right, out of our picture.
cmd npc hostile standing 12
expect 'npc hostile: .* spawning \(true\)' 10
at "$(spot test-field | awk '{ print $1, $2, $3, $4 + 90 }')"
pause 2 # settle: the enemy's proxy stands on the partner's game
staged
mark
pmark
pquery stood position
pcmd optics look
expect_partner 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
expect_partner "gaze: frame up: .+'s eyes, the key back (in it|in the hint bar)" 3
pquery whose gaze
expect_value "$whose" '~' '^theirs 0.0 0.0'
shotpair eyes-optics-frame
# ---- turned to the enemy, by the partner alone ----
pcmd optics turn -90 0
await_pvalue whose '~' '^our own ' 3 gaze
expect_partner 'optics: the look-at follows the optics view' 5
shotpair eyes-optics-left
pcmd optics hack QuickHack.OverheatLvl1Hack
expect_partner 'optics hack: QuickHack.OverheatLvl1Hack on [0-9]+, [0-9.]+ m from our V' 5
expect 'hacks: player [0-9]+ uploads .* on npc [0-9]+' 10
# ---- the scanner up: the look stays past its 3 s ----
pcmd optics turn 1 0
pgame hold 6 15 >/dev/null &
keys=$!
pause 5 # measure: past the 3 s it would have gone back after
pquery whose gaze
expect_value "$whose" '~' '^our own '
wait "$keys" || true
# ---- let go: back to ours ----
await_pvalue whose '~' '^theirs 0.0 0.0' 8 gaze
shotpair eyes-optics-back
pquery stands position
moved=$(awk -v a="$stood" -v b="$stands" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }')
expect_value "$moved" '<=' 0.1
pcmd optics off
expect_partner 'gaze: frame gone' 3
pquery whose gaze
expect_value "$whose" = off
shotpair eyes-optics-gone
cmd npc hostile clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
