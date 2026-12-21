# Two games, a side character's conversations with a guest (story.md, "A guest's own story waits"): near the host (our V 9 m off) the partner's own Viktor does not start his dialogue for its V (the host's world leads there) and it trades with him through our Viktor's proxy; apart (our V far off), its own Viktor talks to it, his repeatable talk choices up (his ripperdoc's shop) and his quest ones closed, and Wilson's conversation (a quest's) is refused; screenshot pairs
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
# runs), Wilson's a quest's (sq_q001_wilson's journal: refused whole). A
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
# loading screen too, its body held 915 m off where it was: refused (our V
# on its way, OwnLeadsNow's `held`; it began there once and ran on beside
# the host, 2026-12-21). Not reached again: its V steps out past the 25 m
# that cut his subphase (AWAY_AT) and back.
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
# His hub, on the partner's own choice widget: the shop's option there, the
# quest's closed ones not (the debt shows only to a V that owes him).
hub=''
for _ in $(seq 1 15); do
  pcmd test choice
  hub=$(pawait 'test choice: [1-9][0-9]* hub\(s\) up' 2 || true)
  [ -z "$hub" ] || break
  pause 1 # settle: his greeting before his talk choice (no line says when)
done
[ -n "$hub" ] || fail "no hub of Viktor's on the partner: $(psince | grep -E 'test choice: |listen: our conversation' | tail -3 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300)"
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
# Wilson's conversation is a quest's (sq_q001_wilson's journal, the
# prologue's): refused on the partner, apart too. WILSON_AT, his counter in
# H10's mall (6 m from him: the 2.50 sectors' wat_sm_lch_gunsmith_01).
pmark
pat "${WILSON_AT:-wilson-counter}"
expect_partner "quest: a side character's conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, scene 0x369c717539b03d4a wat_lch_gunsmith_01\): a quest's" 40
pause 3 # settle: within his dialogue's reach
reject_partner 'quest: a side character.s conversation starts for our V \(scene 0x369c717539b03d4a'
shotpair pair-listen-vendor-wilson
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
