# Two games: our gangers die as our V leaves them 80 m behind, the partner beside them: a body our game cannot read there is asked of the partner's, and lies so as our V comes back
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regions.md, "A body its owner cannot read". Which bodies the engine lets go
# far off is its own (npc 383, 82 m, pair-street-fill 2026-12-27; none in one
# run of three): with none let go there is nothing to judge (no verdict).
ensure host
partner_join
read -r x y z yaw < <(spot test-field)
at "$x $y $z $yaw"
pat "$(awk -v x="$x" 'BEGIN { print x + 3 }') $y $z $yaw"
mark
pmark
cmd npc spawn 5
expect 'npc spawn: 5 gangers ahead' 10
pause 6 # the partner's copies spawn
cmd test query corpses kill
expect 'corpse test: [1-9] ganger' 10
at "$(awk -v x="$x" 'BEGIN { print x + 80 }') $y $z 90"
pause 25 # settle: every body read, or asked and answered
asked=$(since | grep -cE 'corpse: npc [0-9]+.s body could not be read .*asked of the others' || true)
sent=$(since | grep -cE 'corpse: npc [0-9]+ at rest after .*: its bodies sent' || true)
anew=$( (
  since
  psince
) | grep -cE 'corpse: .* its ragdoll started anew' || true)
laid=$(psince | grep -oE 'corpse: proxy [0-9]+ laid as its owner.s body' | sort -u | wc -l)
note "of 5: read and sent $sent, laid by the partner $laid, asked of the partner $asked; ragdolls started anew, both games: $anew"
# A body whose ragdoll the engine let go far off is started anew and read there
# (2026-12-27 18:48), or stays unread and is seen to as our V comes back.
happened "$((anew + asked))" 'ragdoll let go far off'
[ "$((sent + asked))" -ge 5 ] || fail "$((5 - sent - asked)) of the 5 bodies neither sent nor asked of the partner"
[ "$laid" -ge "$sent" ] || fail "the partner laid $laid of the $sent bodies sent"
told=$(psince | grep -cE 'corpse: proxy [0-9]+: its owner cannot read its own body: told how it lies here' || true)
[ "$told" -ge "$asked" ] || fail "the partner told $told of the $asked bodies asked"
[ "$(since | grep -cE 'corpse: our npc [0-9]+, .*laid as the others see it' || true)" = 0 ] || fail "a body laid while our V was 80 m off"
# Back, 35 m south of them, looking at them: far enough not to see them move.
# (40 m east of them is under the ground: V stood half in it, 2026-12-27.)
at "$(awk -v x="$x" -v y="$y" 'BEGIN { print x + 3, y - 34.5 }') $z 0"
# (The engine lets a far body's physics go: its ragdoll started anew.)
pause 15 # settle: a ragdoll a second or two after it is asked for, then the lay
note "started anew: $(since | grep -cE 'corpse: .* its ragdoll started anew' || true)"
laid=$(since | grep -cE 'corpse: our npc [0-9]+, [0-9.]+ m from our V, laid as the others see it' || true)
note "laid on our game: $laid of $asked"
shot pair-corpse-far-host
[ "$laid" -ge "$asked" ] || fail "only $laid of the $asked bodies lie as the partner sees them"
reject 'degraded: fallback corpse pose'
reject_partner 'degraded: fallback corpse pose'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
