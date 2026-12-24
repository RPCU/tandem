# The party list beside the game's own widgets, for real, with the longest name: a partner's call (the phone's own window and portrait), a dialogue's choice hub, a boss's health bar; then the game's HUD hidden (forced) and party_hud off; a screenshot of each for a person to check that nothing overlaps
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep), its call, boss bar and choices only forced then
# Until 2026-12-24 the first three were `presence hud ... on`: the list moved
# out of the way of nothing. Now the game's own widget is up beside it, and
# `test query hud game` reads that from the widget (never from the signal the
# list follows). The rectangles of both are in the log, not judged: the
# game's widgets may place themselves in units of their own.
# Not raised: a story holocall's moving picture. A quest's scene films it, no
# command starts one alone; a partner's call is the same phone window with a
# still portrait. The hidden HUD is forced: the game hides it in scenes and a
# taxi, none of which a command starts.
ensure host link=ask
# 16 characters, the most a name may have, of the widest letter.
name=WWWWWWWWWWWWWWWW
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --name "$name" --hurt 5 --link ask --link-answer-after 4
expect 'joined \(player [0-9]+' 20
# beside WIDGET SHOT WHAT: the game draws WIDGET (call, boss, choices) within
# 15 s; a picture either way, then the count: no widget on it, or no name on
# the list (its entry is drawn for a linked partner alone), no verdict.
beside() {
  local _said='' _rects='' _up=0 _start=$SECONDS
  while ((SECONDS - _start < 15)); do
    query _said hud game
    [[ $_said != *"$1 shown"* ]] || break
    sleep 0.5 # settle: asked again, no line says a widget of the game's is drawn
  done
  pause 1.5 # settle: the widget's opening animation; no line says it ended
  # Both places, in the log.
  query _rects hud rects
  shot "$2"
  # Still up once the picture is taken.
  query _said hud game
  [[ $_said != *"$1 shown"* ]] || ! [[ $_rects =~ (^|\|)name[0-9]+\ [0-9] ]] || _up=1
  happened "$_up" "$3"
}
# The save may load with a call of its own up (Panam's, waiting on a
# choice): the baseline is no holocall and no choice hub, forced.
cmd presence hud holocall off
cmd presence hud choices off
expect 'hud: layout under the health bar \(full\) at [0-9.]+ [0-9.]+' 30
expect 'hud: the game.s HUD modules followed: [0-9]+' 10
# Our call to the partner, answered: the phone's own window. The list below
# its portrait, compact (to look at: clear of it).
mark
cmd presence hud holocall auto
cmd phone call "$name"
expect "holocall: calling $name: the phone.s own call" 10
expect "holocall: on the call with $name: the phone.s own call" 20
beside call hud-layout-holocall "call window of the phone beside the list"
expect 'hud: layout below the holocall \(compact\) at [0-9.]+ [0-9.]+, HUD [0-9]+ x [0-9]+ drawn at [0-9.]+ \(window [0-9]+ x [0-9]+, .*\), holocall up' 5
# Not hung up: that would break the link too, and the list with it. The call
# closes by itself (30 s with its choices up), the link stays.
expect "holocall: the call with $name closed, the link stays" 40
# Asked anew: the line from before the call says the same.
mark
await_report 10 'hud: layout under the health bar \(full\)' presence report
cmd presence hud holocall off
query rects hud rects
[[ $rects =~ (^|\|)name[0-9]+\ [0-9] ]] || fail "the linked partner's name is not on the list ($rects)"
# To look at: small, right under the health bar and buffs at any window
# size (drawn at window height / 2160: three times too large at 720p before),
# the whole name on it.
shot hud-layout-default
# The dialogue choice hub, two options drawn by the game's own dialogue
# widget: compact in place.
mark
cmd presence hud choices auto
cmd story hub
expect 'story: test hub shown' 5
beside choices hud-layout-choices "choice hub of the game beside the list"
expect 'hud: layout under the health bar \(compact\) at 168(\.0+)? 340(\.0+)?, .*choice hub up' 5
mark
cmd story hub close
expect 'story: test hub closed' 5
expect 'hud: layout under the health bar \(full\)' 5
cmd presence hud choices off
# The game hides its HUD: ours goes with it, nameplates too.
mark
cmd presence hud hudhidden on
expect 'hud: party hidden \(the game.s HUD is hidden\)' 5
shot hud-layout-hudhidden
cmd presence hud hudhidden auto
expect 'hud: party shown' 5
# The setting: the list off, the nameplates stay.
cmd coop set party_hud off
expect 'setting: party_hud = off' 10
expect 'hud: party list hidden \(party_hud off\)' 5
shot hud-layout-off
cmd coop set party_hud on
expect 'hud: party list shown' 5
cmd presence report
expect 'hud: layout under the health bar' 5
# The boss's bar, last (she fights until she is killed): the Animals' boss 15
# m ahead, after our V. Top centre, nothing to yield: full, in its place.
mark
cmd god on
cmd boss spawn Character.q110_animals_boss
expect 'bosses: spawning [^ ]+ 15 m ahead at [-0-9.]+ [-0-9.]+ [-0-9.]+ \(true\)' 10
await 'npc hostile: now hostile' 20 >/dev/null || true # (no boss, no bar: beside says so)
beside boss hud-layout-boss "boss health bar of the game beside the list"
expect 'hud: layout under the health bar \(full\) at 168(\.0+)? 340(\.0+)?, .*boss bar up' 5
cmd boss kill
expect 'bosses: our boss [0-9]+ killed \(test\)' 5
await_value gone '~' 'boss hidden' 20 hud game
reject 'watchdog: game thread silent'
cmd presence hud holocall auto
cmd presence hud choices auto
