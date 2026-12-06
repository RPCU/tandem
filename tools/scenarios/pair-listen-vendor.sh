# Two games, a side character takes the partner (a guest) for a passer-by (story.md, "A guest's own story waits"): the partner at Viktor's stool, our V (the host) 9 m off; the partner's game has its own Viktor (his spawn set runs) but starts no dialogue of his for its V (no conversation, no talk choice: its scene refused), and the partner trades with him through our Viktor's proxy (progression.md); screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# SCENE_AT (a fixture or "X Y Z [YAW]") is where the partner's V stands, by
# default at Viktor's stool facing him (vik-stool, 1.3 m): within the 8 m
# that start his dialogue, his talk choices in reach all round (research
# story.md §13.243). Our V at HOST_AT (vik-garage, 9 m off) is beyond those
# 8 m: no conversation of ours for the partner to hear (pair-listen-host
# has one). A frozen guest runs default_dialogs.questphase but for its
# scenes (story::RunsFrozen, §13.247): since #627 Viktor greeted the
# partner's V and offered it his talk choices from its own game.
scene_at=${SCENE_AT:-vik-stool}
at "${HOST_AT:-vik-garage}"
partner_join
# From before the partner's join: its game reaches Viktor's dialogue as its
# V arrives beside ours (within 25 m of his clinic; the dialogue's other
# start needs no distance, §13.247), before pat returns.
join_file=$pmark_file join_line=$pmark_line
pat "$scene_at"
expect_partner_from "$join_file" "$join_line" "quest: a side character's conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, resource 0x[0-9a-f]+\)" 20
pause 5 # settle: within 8 m of Viktor, where his dialogue would take the partner's V; no line says it did not
# No conversation of the partner's own, no hub of it, no talk choice up.
reject_partner "listen: our conversation (is heard by|.s hub up)"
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
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
