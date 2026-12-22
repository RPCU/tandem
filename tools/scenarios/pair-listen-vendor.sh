# Two games, a side character's conversations with a guest (story.md, "A guest's own story waits"): near the host (our V 9 m off) the partner's own Viktor does not start his dialogue for its V (the host's world leads there) and it trades with him through our Viktor's proxy; apart (our V far off), its own Viktor talks to it, his repeatable talk choices up (his ripperdoc's shop) and his quest ones closed; at H10's mall the melee trainer's starts, his fights and their tease closed, and Wilson's (a quest's) is refused if his save runs it; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# SCENE_AT (a fixture or "X Y Z [YAW]") is where the partner's V stands, by
# default at Viktor's stool facing him (vik-stool, 1.3 m): within the 8 m
# that start his dialogue, his talk choices in reach all round (research
# story.md §13.243). Our V at HOST_AT (vik-garage, 9 m off) is beyond those
# 8 m: no conversation of ours for the partner to hear (pair-listen-host
# has one). A frozen guest runs default_dialogs.questphase (story::RunsFrozen,
# §13.247): its scenes by what they write (core conversations::KindOf,
# §13.249): Viktor's is mixed (his debt and the chip's talk closed, the rest
# runs), Wilson's a quest's (sq_q001_wilson's journal: refused whole), the
# melee trainer's mixed (his mq025 fights and tease closed, §13.435). A
# quest's scene waiting at his clinic from the partner's own save (Fool on the
# Hill's mural, mq033) offers nothing either (§13.252).
scene_at=${SCENE_AT:-vik-stool}
viktor='scene 0xdc84f496178163ff victor_vector_default'
ensure host
at "${HOST_AT:-vik-garage}"
partner_join
# From before the partner's join: its game reaches Viktor's dialogue as its
# V arrives beside ours (within 25 m of his clinic; the dialogue's other
# start needs no distance, §13.247), before pat returns.
join_file=$pmark_file join_line=$pmark_line
pat "$scene_at"
# Its quest options closed once our quests are frozen (every 3 s, OpenWorld.reds).
expect_partner_from "$join_file" "$join_line" "conversations: 0xdc84f496178163ff \(victor_vector_default\): 4 quest option\(s\) closed to our V" 30
# The host's world leads where the partner's V stands (OpenWorld.reds' tick).
expect_partner_from "$join_file" "$join_line" "openworld: our NCPD activities wait: the host's world leads here" 20
# Near the host, Viktor is the host's (its proxy): the partner's own does not
# talk to it. His dialogue's node is reached as the partner's V comes within
# 8 m; at the join too (its time start), its V still at its own save's spot
# and its options not closed yet (they load as the freeze starts): refused
# then for that, a line of its own (2026-12-06 20:37). Behind the arrival's
# loading screen too, from the world's rebuild, its body held 915 m off
# where it was: it waits (our V on its way, OwnLeadsNow's `held`; it began
# there once, in the 0.1 s before the hold, and ran on beside the host,
# 2026-12-21), then is dropped as its V landed beside ours (the same line).
# Not reached again: its V steps out past the 25 m that cut his subphase
# (AWAY_AT) and back.
viktor_near="quest: a side character's conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, $viktor\): the host's world leads here"
if ! pawait_from "$join_file" "$join_line" "$viktor_near" 10 >/dev/null; then
  pat "${AWAY_AT:-misty-counter}"
  pause 5 # settle: Viktor's subphase cut as the partner's V goes
  pat "$scene_at"
fi
expect_partner_from "$join_file" "$join_line" "$viktor_near" 20
pause 5 # settle: within 8 m of Viktor, where his dialogue would take the partner's V; no line says it did not
reject_partner "listen: our conversation (is heard by|.s hub up)"
reject_partner "quest: a side character.s conversation starts for our V \($viktor"
pcmd test choice
expect_partner 'test choice: 0 hub\(s\) up' 5
# Nothing of Viktor's touches either story: no hold or restriction.
reject 'story: weapons lowered'
reject 'story: private scene'
reject_partner 'story: weapons lowered'
reject_partner 'story: private scene'
shotpair pair-listen-vendor-1
# Viktor is ours (our region): the partner trades with him through our
# proxy, which opens its own Viktor's shop: one its own world has only
# since his spawn set runs on a frozen guest (§13.245).
pmark
pcmd vendor open
expect_partner 'vendor: (shop open: |.* stays shut: |no vendor.s proxy within 6 m)' 15
psince | has -F 'vendor: shop open: ' || fail "the partner could not trade with Viktor: $(psince | grep -E 'vendor: ' | tail -1 | sed 's/.*vendor: //' | cut -c1-200)"
expect_partner 'vendor: shop open: .*our own vendor [0-9a-f]+' 5
pause 2 # settle: the screenshots show the shop's screen
shotpair pair-listen-vendor-shop
pcmd vendor close
expect_partner 'vendor: shop closed' 10

# Apart: our V goes far off (FAR_AT, kabuki-market by default: 880 m, past
# the 190 m that ends a group), the partner's world leads where it stands.
pmark
apart_file=$pmark_file apart_line=$pmark_line
at "${FAR_AT:-kabuki-market}"
expect_partner 'openworld: our NCPD activities run: ours lead here' 40
# Viktor's dialogue starts for the partner's V from its own game: as it
# stands there (its time start) or as it comes back within 8 m (past the
# 25 m that cut his subphase: Misty's counter, 32 m off).
if ! pawait "quest: a side character's conversation starts for our V \($viktor, mixed, its quest options closed\)" 10 >/dev/null; then
  pat "${AWAY_AT:-misty-counter}"
  pause 5 # settle: Viktor's subphase cut as the partner's V goes
  pat "$scene_at"
fi
expect_partner_from "$apart_file" "$apart_line" "quest: a side character's conversation starts for our V \($viktor, mixed, its quest options closed\)" 30
# Which way it started: the engine's own start after his gate waited for
# the landing (elsewhere::Gates), or one held on the way and given back
# ("tried again": his scene then played without its talk choices, no hub,
# 3 of 3 on 2026-12-22).
note "Viktor's start: $(psince | grep -E "gates waited while our V|conversation starts for our V \($viktor" | tail -2 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300)"
# His hub, on the partner's own choice widget: the shop's option there, the
# quest's closed ones not (the debt shows only to a V that owes him).
hub=''
for _ in $(seq 1 15); do
  pcmd test choice
  hub=$(pawait 'test choice: [1-9][0-9]* hub\(s\) up' 2 || true)
  [ -z "$hub" ] || break
  pause 1 # settle: his greeting before his talk choice (no line says when)
done
# None: which running choice nodes our freeze emptied says whether another
# scene's empty hub (Fool on the Hill's mural talk, mq033, waiting at his
# clinic from the partner's save) stood in place of his (round 33,
# 2026-12-21: no hub ever up, his node 840 offered all but one).
[ -n "$hub" ] || fail "no hub of Viktor's on the partner: $(psince | grep -E 'test choice: |listen: our conversation' | tail -3 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300); running nodes: $(psince | grep -E 'story choices: .* choice node [0-9]+:' | sed 's/.*story choices: //' | tr '\n' '|' | cut -c1-400)"
note "partner's hub: ${hub#*test choice: }"
has -F 'Need to think on replacing my implants.' <<<"$hub" || fail "Viktor's ripperdoc option is not offered to the partner: ${hub#*test choice: }"
! has -F 'Want to pay off my debt.' <<<"$hub" || fail "Viktor's debt (a quest's option) is offered to the partner"
! has -F 'Why am I seeing his memories?' <<<"$hub" || fail "the chip's talk (a quest's option) is offered to the partner"
! has -F "Let's talk Johnny and the chip." <<<"$hub" || fail "the way into the chip's talk (q101's) is offered to the partner"
! has -F 'saw a weird mural on the wall.' <<<"$hub" || fail "Fool on the Hill's talk (mq033, a quest's scene) is offered to the partner"
has -F "How's biz?" <<<"$hub" || fail "Viktor's small talk is not offered to the partner: ${hub#*test choice: }"
# The closures that took, each running choice node's (the scenes held vary
# with the partner's save: noted, not required).
note "$(psince | grep -cF 'story choices: ') story choices line(s): $(psince | grep -E 'story choices: .* choice node [0-9]+: [0-9]+ talk choice' | sed 's/.*story choices: //' | tr '\n' '|' | cut -c1-300)"
shotpair pair-listen-vendor-own
# H10's mall, apart (WILSON_AT, Wilson's counter, 6 m from him: the 2.50
# sectors' wat_sm_lch_gunsmith_01; research story.md §13.435). The Little
# China melee trainer next door (his loading entity 30 m off, his scene
# within 50 m of him) is mixed: his mq025 fights' options and his tease
# (behind pause 63, a gate) closed, his shop runs: it starts for the
# partner's V (round 30, 2026-12-21: refused whole as a quest's, a guest
# apart could not buy there).
melee='scene 0xbfabe6d6386f60d8 wat_lch_melee_01'
wilson='scene 0x369c717539b03d4a wat_lch_gunsmith_01'
pmark
pat "${WILSON_AT:-wilson-counter}"
# Closed with the others as the quests froze (since the join).
expect_partner_from "$join_file" "$join_line" "conversations: 0xbfabe6d6386f60d8 \(wat_lch_melee_01\): 5 quest option\(s\) closed to our V" 5
# Behind the teleport's loading screen, its body still held, his gate waits
# and runs once the body is back (refused there and never met again, the
# trainer stayed silent, 2026-12-21 22:24:56).
expect_partner "quest: a side character's conversation starts for our V \($melee, mixed, its quest options closed\)" 40
pause 3 # settle: within both dialogues' reach
reject_partner "quest: a side character.s conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, $melee\)"
# Wilson's is a quest's (sq_q001_wilson's journal): refused if his dialogue
# runs in the partner's save. His own gates come first, as on a solo game:
# his default_on (off while q101 or mq011 run, set back after), his spawn,
# V within 30 m of him. Off in the partner's save (rounds 30 and 34,
# 2026-12-21: default_on 0, meet_wilson Succeeded), his half is skipped:
# the game's own gate, not our freeze.
pquery wilson_on fact wat_lch_gunsmith_01_default_on
if [ "$wilson_on" = 0 ]; then
  note "Wilson's half skipped: his default dialogue is off in the partner's save (wat_lch_gunsmith_01_default_on = 0, the game's own gate)"
elif ! pawait "quest: a side character's conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, $wilson\): a quest's" 40 >/dev/null; then
  for name in q001_spawn_wilson_attention q101_spawn_wilson_attention; do
    pcmd test query fact "$name"
  done
  for entry in meet_wilson 02_talk_to_wilson; do
    pcmd test query journal "quests/side_quest/sq_q001_wilson/wilson/$entry"
  done
  pause 1 # settle: the queries' answers in the partner's log
  fail "Wilson's dialogue on (default_on $wilson_on) but not met on the partner within 40 s: $(psince | grep -E 'test query: (fact|journal) ' | sed 's/.*test query: //' | tr '\n' '|' | cut -c1-400)"
fi
reject_partner "quest: a side character.s conversation starts for our V \($wilson"
shotpair pair-listen-vendor-wilson
# The melee trainer's shop through his own hub, as Viktor's: MELEE_AT
# (melee-trainer, 1.4 m in front of his workspot, facing him); his shop's
# option first on his hub ("What've you got on sale?", 3.0), mq025's
# closed; ChoiceApply (F, key code 33) takes the first, as the game
# selects it (vendor-guest).
pat "${MELEE_AT:-melee-trainer}"
hub=''
for _ in $(seq 1 15); do
  pcmd test choice
  hub=$(pawait 'test choice: [1-9][0-9]* hub\(s\) up' 2 || true)
  [ -z "$hub" ] || break
  pause 1 # settle: his greeting before his talk choice (no line says when)
done
[ -n "$hub" ] || fail "no hub of the melee trainer's on the partner: $(psince | grep -E 'test choice: ' | tail -2 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-200); running nodes: $(psince | grep -E 'story choices: .* choice node [0-9]+:' | sed 's/.*story choices: //' | tr '\n' '|' | cut -c1-300)"
note "the melee trainer's hub: ${hub#*test choice: }"
has -F ": \"What've you got on sale?\"" <<<"$hub" || fail "the melee trainer's first option is not his shop's: ${hub#*test choice: }"
! has -F 'fights...' <<<"$hub" || fail "mq025's fights (a quest's options) are offered to the partner"
pmark
pgame key 33 >/dev/null
expect_partner 'vendor: the shop.s screen is up' 15
pause 2 # settle: the screenshots show the shop's screen
shotpair pair-listen-vendor-melee-shop
pcmd vendor close
expect_partner 'vendor: shop closed' 10
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
