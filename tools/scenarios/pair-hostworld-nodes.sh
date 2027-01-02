# Two games whose worlds differ by one piece of the story's set dressing: 22 road barriers of a street race's finish in Kabuki, put up on our world alone; the partner has none before it joins, has ours once it has joined, and none again at home by its own save; every world node and prefab variant it can switch is switched, near its V too and through its quest freeze, and neither game crashes
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# regression: passed in game 2026-12-20 (sweep, instances a and c), before its two worlds differed
# and before a change near its V was asked of it (2027-01-02)
# needs two games
# docs/architecture/story.md, "The host's world", item 5; engine facts
# §13.193 (questWorldStateSystem's maps, read behind the layout check).
# The piece: the variant finish_barriers of the race's prefab
# (#loc_sq024_watson_racetrack_gameplay, quest sq024), which only the story
# switches, by the quest node questTogglePrefabVariant: what `story world
# variant REF NAME show|hide` runs here (Codeware's ToggleVariant). Off in
# the world data, in a sector of the open world and under no quest prefab,
# so a game that has not reached the race never set it. The two test saves
# stand at the same point of the story: before 2026-12-24 nothing differed,
# 0 pieces were switched and nothing was proven (round-1).
# Nothing stays: test games never save (saves = off), the partner goes home
# by its own save, and ours is hidden again at the end (by the next test
# reset when the run ends before).
# To look at, all from the fixture race-finish, 21 m from the barriers:
#   pair-hostworld-nodes-partner-before   its own world: an empty street
#   pair-hostworld-nodes-host             ours: the barriers up
#   pair-hostworld-nodes-partner-joined   the same barriers on its screen
#   pair-hostworld-nodes-partner-live     taken down and put up again before its eyes
#   pair-hostworld-nodes-partner-home     its own world again: empty
PARTNER_KEYS="host_world=on"
piece="#loc_sq024_watson_racetrack_gameplay finish_barriers"
# state_is ours|partner WORDS SECS: the piece's state in that game's world,
# asked every 2 s until it is one of WORDS (a|b).
state_is() {
  local who=$1 words=$2 secs=$3 start=$SECONDS
  while :; do
    if [ "$who" = ours ]; then
      mark
      cmd story world variant "$piece"
      expect "world: variant $piece: [a-z ]+ here, the host's word asks" 10
      if since | has -E "world: variant $piece: ($words) here,"; then break; fi
    else
      pmark
      pcmd story world variant "$piece"
      expect_partner "world: variant $piece: [a-z ]+ here, the host's word asks" 10
      if psince | has -E "world: variant $piece: ($words) here,"; then break; fi
    fi
    ((SECONDS - start < secs)) || return 1
    sleep 2 # settle: its state is only answered when asked, no line comes by itself: asked again
  done
  echo "  ok ($who): the piece is $words"
}
# (tools/scenario.sh's own once it has one.)
if ! declare -F happened >/dev/null; then
  happened() { note "HAPPENED: $1 $2"; }
fi
ensure host host_world=on
# Our world's state is read as on 2.50 (the feature `world nodes` on).
cmd story world nodes
expect 'world: world state: [0-9]+ world nodes set by quests, [0-9]+ prefabs with [0-9]+ variants set' 10
reject 'world state: unavailable'
state_is ours 'never set|hidden' 5 || fail "our story has the race's barriers up already: this save cannot show the difference"
# ---- the partner's own world, before it joins ----
# (Its own reset runs while ours does, partner_early: waited for first, as
# partner_join does, or two resets would mix in one game. partner_join
# resets it once more.)
ready=''
! early_done || ready=1
# shellcheck disable=SC2086 # (PARTNER_KEYS: tandem.ini keys, split)
output=$(pgame ensure off $PARTNER_KEYS 2>&1) || fail "the partner game ($partner) is not running this build: $(tail -1 <<<"$output")"
! grep -qE '^launched|reloaded' <<<"$output" || ready=''
pmark
[ -n "$ready" ] || partner_reset
state_is partner 'never set|hidden' 10 || fail "the partner's own story has the race's barriers up already, or its game did not say: $(psince | grep -aE 'world: variant ' | tail -1 | sed 's/.*world: //')"
pat race-finish
pause 3 # settle: the street streamed in at full detail before the picture; no line says when
pshot pair-hostworld-nodes-partner-before
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')" # (2026-12-24) never on our V's spot
# ---- ours differs: the barriers up, as the race's quest puts them ----
at test-field
mark
cmd story world variant "$piece" show
expect "world: variant $piece: switched here to show" 5
# (Said once, within a second of the switch: awaited before state_is marks
# the log anew.)
expect "host world: our world's [0-9]+ world nodes and [1-9][0-9]* prefab variants set by our story, said to the guests" 10
state_is ours shown 10 || fail "the engine did not put the barriers up in our own world"
# What differs, not what our world says set: two equal saves say hundreds.
# (Both read above: absent from the partner's world, up in ours.)
happened 1 "piece of the story's world up in ours and absent from the partner's"
at race-finish
pause 3 # settle: the street streamed in at full detail before the picture; no line says when
shot pair-hostworld-nodes-host
at test-field
partner_join
# (Our keys were resolved, and our world's nodes said, once our session
# began: at the hosting, before the mark (b32). The joiner gets them from
# the session's record: its lines below.)
expect_partner 'home: in the host.s world; our V.s record begins' 20
expect_partner 'host world: [1-9][0-9]* of the catalogue.s [0-9]+ story world nodes and prefabs name a node in our world' 30
# One or more, never 0: nothing switched proves nothing.
expect_partner 'host world: the host.s world nodes and variants here: [1-9][0-9]* switched' 40
# (Near its V or not: a switch waits for nothing since 2027-01-02.)
state_is partner shown 60 || fail "the race's barriers are up in our world and not in the partner's"
# A pass over the catalogue takes about 5 s, each switch 0.1 s at most.
pmark
pcmd story world nodes
expect_partner 'world: world state: [0-9]+ world nodes set by quests.*the host.s word usable true; [1-9][0-9]* switched, [0-9]+ differ from the host.s now \([0-9]+ not in our world: switchable left 0\)' 10
# ---- what it sees ----
pat race-finish
pause 3 # settle: the street streamed in at full detail before the picture; no line says when
pshot pair-hostworld-nodes-partner-joined
# ---- a change before both Vs' eyes: the partner at the race's finish ----
mark
cmd story world variant "$piece" hide
expect "world: variant $piece: switched here to hide" 5
state_is partner hidden 30 || fail "our barriers went and the partner's, before its eyes, did not"
mark
cmd story world variant "$piece" show
expect "world: variant $piece: switched here to show" 5
state_is partner shown 30 || fail "our barriers came back and the partner's, before its eyes, did not"
pause 2 # settle: the barriers drawn again before the picture; no line says when
pshot pair-hostworld-nodes-partner-live
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')" # (2026-12-24) never on our V's spot
# ---- home: its own save loads, its own world again ----
pmark
pcmd coop leave
expect_partner 'home: our V.s record written; loading our own save' 20
expect_partner 'home: our V.s co-op gains are given and saved' 120
state_is partner 'never set|hidden' 20 || fail "the host's barriers stayed in the partner's own world"
pat race-finish
pause 3 # settle: the street streamed in at full detail before the picture; no line says when
pshot pair-hostworld-nodes-partner-home
# ---- ours as it was ----
mark
cmd story world variant "$piece" hide
expect "world: variant $piece: switched here to hide" 5
state_is ours hidden 10 || fail "our own barriers stayed up"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
