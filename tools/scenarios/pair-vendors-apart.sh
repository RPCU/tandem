# Two games, the three shops a guest may use apart from the host since their story writes are muted (research story.md §13.436): the Kabuki bar's barman, the Japantown junk shop (his shop's service point pin run on the way) and Zane each start for the partner's V as mixed as it crosses his gate on foot (then put at his counter), their writes muted and closures counted, his shop opened through his own hub and closed, his muted facts unchanged and no quest resumed; a vendor whose default dialogue is off in the partner's save skipped, saying so; beside the Kabuki netrunner (a quest's, refused) the notice once per visit; screenshot pairs
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-23 00:55, the three shops trading (instances a and c)
# Our V stays at HOST_AT (niwaki-plaza by default: 690 m or more from
# each shop, past the 190 m that end a group), the partner's world leads
# where it stands. Its spots, from the sectors (testing.md, Fixtures):
# 1.4 to 1.6 m in front of each vendor's workspot, facing him (within the
# 2.5 m of vendors::kReach for the netrunner's notice). A frozen guest's
# scenes by what they write (core conversations::KindOf, §13.249): the
# barman's mixed (q004's 21.0, 21.1, 76.0 closed, its two map pin
# conditions never true, four q004 facts muted: 9 entries), the junk
# shop's (q105_04c_shop_visited muted: 1), Zane's (mq030_zane_met and his
# discount's memo muted: 2); the netrunner's a quest's (q305), refused whole.
# Each one's own gate first, as on a solo game: its default_on fact (0:
# the game has him off in this save, his part skipped). Then the partner's
# V crosses his gate on foot as a player does (pcross): put 4 to 7 m
# outside the distance that starts his conversation (the scene data,
# research story.md §13.247, §13.445: the barman's 80 m and the junk
# shop's 100 m of their loading entities, Zane's 30 m of him), landed,
# then walking 6 to 12 m inside (the navmesh's walk reaches some 25 m:
# none from 80 m, round 141440); his start is judged on foot, never in a
# teleport's first frames (pair-listen-vendor: Viktor's hub missing so).
# Started, the partner's V is teleported to his counter for his hub: his
# spawn and cast came with the start. The pairs of spots, from the 2.51
# sectors' AI spots (testing.md, Fixtures), each with a second should the
# navmesh offer no walk across the first.
ensure host
at "${HOST_AT:-niwaki-plaza}"
partner_join
join_file=$pmark_file join_line=$pmark_line
# Before any shop: the muted facts as the partner's save has them, and our
# muted writes' own fact (tandem_guest_unwritten, 1 once one ran).
muted_facts='q004_start q004_barman_question_available q004_judy_prop_setup_done q105_04c_shop_visited mq030_zane_met mq030_zane_discount mq030_active'
# (before_NAME: each one's value.)
for name in $muted_facts tandem_guest_unwritten; do
  pquery value fact "$name"
  printf -v "before_$name" '%s' "$value"
done
# Closed as the quests froze (since the join).
expect_partner_from "$join_file" "$join_line" "conversations: 0xcd4694f369eaadd3 \(wat_kab_foodshop_02\): 9 quest option\(s\) closed to our V" 30
expect_partner_from "$join_file" "$join_line" "conversations: 0xbc9dac342d30e834 \(wbr_jpn_junk_01\): 1 quest option\(s\) closed to our V" 5
expect_partner_from "$join_file" "$join_line" "conversations: 0x0?3df1f5aae8d7189 \(cct_dtn_cloth_01\): 2 quest option\(s\) closed to our V" 5

# hub: the hub on the partner's choice widget, 15 tries 1 s apart ("" none;
# from a new mark: an earlier hub's line is not read again).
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
# take_choice HUB [EXPECT]: the partner's choice key (ChoiceApply: F, key
# code 33) on its hub HUB, pressed again while the game has not taken it.
# After a loading screen the game takes input again about a second after
# the landing (its HUD back): the barman's hub was up before that, a key
# 0.8 s after the landing was lost and his hub stayed "[Sit] Hey." (round
# 151447; his sit has no condition before its first write, node 495: the
# scene data, research story.md §13.436). Taken: EXPECT in the log within
# 5 s, or (none given) the hub no longer HUB 3 s on. At most three
# presses, each only while the hub is still HUB (a choice taken twice is
# never pressed).
take_choice() {
  local was=${1#*test choice: } expect=${2:-} now from_file from_line
  for _ in 1 2 3; do
    pmark
    from_file=$pmark_file from_line=$pmark_line
    pgame key 33 >/dev/null
    if [ -n "$expect" ]; then
      pawait "$expect" 5 >/dev/null && return 0
    else
      pause 3 # settle: a taken choice puts its hub down (no line says when)
    fi
    pmark
    pcmd test choice
    now=$(pawait 'test choice: ' 3 || true)
    now=${now#*test choice: }
    if [ "$now" != "$was" ]; then
      [ -z "$expect" ] || expect_partner_from "$from_file" "$from_line" "$expect" 15
      return 0
    fi
    note "the partner's choice key was not taken (its hub unchanged: $was): pressed again"
  done
  fail "the partner's choice key was never taken on its hub ($was), three presses"
}
# The place (0 first) of option TEXT among a hub line's options ("" none).
option_at() {
  local n
  n=$(grep -o '"[^"]*"' <<<"$1" | grep -nxF "\"$2\"" | head -1 | cut -d: -f1)
  [ -z "$n" ] || echo $((n - 1))
}
# Shop NAME's hub up: option TEXT taken (the cursor moved down to it by the
# mouse wheel, ChoiceApply: F, key code 33), his shop's screen up, closed.
buy_through_hub() {
  local name=$1 hub=$2 text=$3 at
  at=$(option_at "$hub" "$text")
  [ -n "$at" ] || fail "$name's shop option (\"$text\") is not on his hub: ${hub#*test choice: }"
  [ "$at" = 0 ] || pgame wheel down "$at" >/dev/null || fail "the partner's mouse wheel did not turn (tools/game.sh wheel)"
  pause 1 # settle: the cursor on the shop's option
  take_choice "$hub" 'vendor: the shop.s screen is up'
  pause 2 # settle: the screenshots show the shop's screen
  shotpair "pair-vendors-apart-$name-shop"
  pcmd vendor close
  expect_partner 'vendor: shop closed' 10
}
# pick_option NAME HUB TEXT: the cursor moved to option TEXT of HUB by the
# mouse wheel, from where it is (`test query selected`; unread: the top),
# then taken (take_choice).
pick_option() {
  local name=$1 hub=$2 text=$3 at sel=0 step
  at=$(option_at "$hub" "$text")
  [ -n "$at" ] || fail "$name's option \"$text\" is not on his hub: ${hub#*test choice: }"
  pquery sel selected
  [[ $sel =~ ^[0-9]+$ ]] || sel=0
  if ((at > sel)); then
    step="down $((at - sel))"
  elif ((at < sel)); then
    step="up $((sel - at))"
  else
    step=''
  fi
  # shellcheck disable=SC2086 # step is "DIRECTION N"
  [ -z "$step" ] || pgame wheel $step >/dev/null || fail "the partner's mouse wheel did not turn (tools/game.sh wheel)"
  pause 1 # settle: the cursor on the option
  take_choice "$hub"
}
# The facts of FACTS as before (a muted write never reaches them).
facts_unchanged() {
  local name value was
  for name in "$@"; do
    pquery value fact "$name"
    was=before_$name
    [ "$value" = "${!was}" ] || fail "the partner's $name went from ${!was} to $value: a story write was not muted"
  done
  note "unchanged on the partner: $*"
}
# Its default dialogue on in the partner's save (else skipped, said why).
gate_on() {
  local value
  pquery value fact "$1_default_on"
  if [ "$value" = 0 ]; then
    note "$2 skipped: his default dialogue is off in the partner's save ($1_default_on = 0, the game's own gate)"
    return 1
  fi
}

# The Kabuki bar's barman (BARMAN_AT, kabuki-barman): "[Sit] Hey." first
# (3.0, his only way in: it writes q004_start = 0, muted, node 495), then
# his hub 21 without q004's options; his shop is "What can I get here?"
# (21.3), after "Lizzie still work here?".
barman='scene 0xcd4694f369eaadd3 wat_kab_foodshop_02'
# (walked_in NAME SCENE COUNTER: his start since the landing outside, on
# foot; then the partner's V at his counter. A teleport toward him after
# the start: whether his scene's own leave distance ends it on such a
# move is not read; his hub missing then says so.)
walked_in() {
  expect_partner "quest: a side character's conversation starts for our V \($2, mixed, its quest options closed\)" 30
  reject_partner "conversation starts for our V \($2.*judged where it lands"
  note "$1's conversation started as the partner's V crossed his gate on foot"
  pat "$3"
  pause 2 # settle: the game takes input a second after a loading screen's landing (its HUD back; no line says when)
}
pmark
pat "${BARMAN_OUT:-barman-out}"
partner_leads 45
if gate_on wat_kab_foodshop_02 "The Kabuki barman"; then
  pcross "${BARMAN_OUT:-barman-out}" "${BARMAN_IN:-barman-in}" barman-out-2 barman-in-2
  walked_in "The barman" "$barman" "${BARMAN_AT:-kabuki-barman}"
  partner_hub
  [ -n "$hub" ] || fail "no hub of the barman's on the partner: $(psince | grep -E 'test choice: ' | tail -2 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-200)"
  note "the barman's first hub: ${hub#*test choice: }"
  has -F '"[Sit] Hey."' <<<"$hub" || fail "the barman's way in (\"[Sit] Hey.\") is not offered: ${hub#*test choice: }"
  take_choice "$hub"
  partner_hub
  [ -n "$hub" ] || fail "no hub of the barman's after \"[Sit] Hey.\" on the partner"
  note "the barman's hub: ${hub#*test choice: }"
  ! has -F 'Looking for Evelyn.' <<<"$hub" || fail "q004's \"Looking for Evelyn.\" is offered to the partner"
  ! has -F 'Know Evelyn well?' <<<"$hub" || fail "q004's \"Know Evelyn well?\" is offered to the partner"
  # The sit's write ran into ours (a 0 before: 1 now; the fact it stands
  # for unchanged).
  pquery value fact tandem_guest_unwritten
  if [ "$before_tandem_guest_unwritten" = 0 ]; then
    [ "$value" = 1 ] || fail "the barman's muted write (node 495, q004_start) did not run into tandem_guest_unwritten (still $value)"
  else
    note "tandem_guest_unwritten was already $before_tandem_guest_unwritten in the partner's save: the muted write is not told apart"
  fi
  buy_through_hub barman "$hub" 'What can I get here?'
  facts_unchanged q004_start q004_barman_question_available q004_judy_prop_setup_done
  # Up from his stool as a player leaves, before any teleport: his seated
  # hub's "[Get up] Better get goin'.", then out of the sit's workspot and
  # scene. Teleported off the stool, V stayed in both, took the view's
  # input and never walked: the junk shop's walk failed (20:53 and 21:37,
  # 2026-12-22).
  partner_hub
  [ -n "$hub" ] || fail "no hub of the barman's on the partner after his shop closed"
  pick_option "The barman" "$hub" "[Get up] Better get goin'."
  pfree 15 "after the barman's \"[Get up] Better get goin'.\""
  note "the partner's V got up from the barman's stool and left his scene"
fi

# The Kabuki netrunner (YOKO_AT, kabuki-netrunner, 1.4 m from her): a
# quest's (q305), refused; our V told once per visit (Vendors.reds
# TellRefused, Vendor-StoryHeld), again after it went (YOKO_AWAY_AT,
# kabuki-east-road: no vendor within reach) and came back.
yoko='scene 0xd9352492ce055235 wat_kab_netrunner_01'
told="vendor: .* won't talk to our V: its conversation is a quest's, the host's story"
pmark
pat "${YOKO_AT:-kabuki-netrunner}"
if gate_on wat_kab_netrunner_01 "The Kabuki netrunner"; then
  expect_partner "quest: a side character's conversation is not started for our V \(phase 0x[0-9a-f]+ node [0-9]+, $yoko\): a quest's" 40
  expect_partner "$told" 10
  pause 5 # settle: five more of the vendors' 1 s ticks beside her
  psynced
  n=$(psince | grep -cE "$told" || true)
  [ "$n" = 1 ] || fail "the netrunner's notice came $n times in one visit"
  reject_partner "quest: a side character.s conversation starts for our V \($yoko"
  shotpair pair-vendors-apart-netrunner
  pat "${YOKO_AWAY_AT:-kabuki-east-road}"
  pause 3 # settle: the vendors' tick saw no vendor beside our V
  pmark
  pat "${YOKO_AT:-kabuki-netrunner}"
  expect_partner "$told" 20
fi

# The Japantown junk shop (JUNK_AT, jpn-junk): his shop is his hub's
# first option ("Got anything interesting?"); q105_04c_shop_visited is
# written (muted) as our V leaves his hub, by the next spot.
# His shop's service point pin (journal node 6) runs at each visit just
# before his scene: held as the story's, he never started (round 123549,
# 2026-12-22; research story.md §13.445); it runs since.
junk='scene 0xbc9dac342d30e834 wbr_jpn_junk_01'
if gate_on wbr_jpn_junk_01 "The Japantown junk dealer"; then
  pcross "${JUNK_OUT:-junk-out}" "${JUNK_IN:-junk-in}" junk-out-2 junk-in-2
  expect_partner "quest: a vendor's service point pin runs on our frozen game \(points_of_interest/service_points/wbr_jpn_junk_01\)" 30
  walked_in "The junk dealer" "$junk" "${JUNK_AT:-jpn-junk}"
  partner_hub
  [ -n "$hub" ] || fail "no hub of the junk dealer's on the partner: $(psince | grep -E 'test choice: ' | tail -2 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-200)"
  note "the junk dealer's hub: ${hub#*test choice: }"
  buy_through_hub junk "$hub" 'Got anything interesting?'
fi

# Zane (ZANE_AT, zane-counter): his shop first on either hub, a V's whose
# mq030 has not made him grateful ("Wanna buy some expensive clothes.") or
# a grateful one's ("Got anything new on offer?", his discount's price set,
# its memo muted).
# (The game's logs write a hash without its leading zero: 0x3df1….)
# His pin runs once, before his 80 m gate, as his phase starts: in the
# partner's save already, or as it comes (not required).
zane='scene 0x0?3df1f5aae8d7189 cct_dtn_cloth_01'
pmark
pat "${ZANE_OUT:-zane-out}"
# The junk dealer's hub left behind.
facts_unchanged q105_04c_shop_visited
if gate_on cct_dtn_cloth_01 "Zane"; then
  pcross "${ZANE_OUT:-zane-out}" "${ZANE_IN:-zane-in}" zane-out-2 zane-in-2
  walked_in Zane "$zane" "${ZANE_AT:-zane-counter}"
  ! pmark_file=$join_file pmark_line=$join_line psince | has -F 'service_points/cct_dtn_cloth_01' || note "Zane's service point pin ran on the partner"
  partner_hub
  [ -n "$hub" ] || fail "no hub of Zane's on the partner: $(psince | grep -E 'test choice: ' | tail -2 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-200)"
  note "Zane's hub: ${hub#*test choice: }"
  if has -F '"Got anything new on offer?"' <<<"$hub"; then
    buy_through_hub zane "$hub" 'Got anything new on offer?'
  else
    buy_through_hub zane "$hub" 'Wanna buy some expensive clothes.'
  fi
  # His hub left behind (mq030_zane_met is written as our V leaves it).
  pat "${ZANE_AWAY_AT:-jpn-junk}"
  facts_unchanged mq030_zane_met mq030_zane_discount mq030_active
fi
pquery value fact tandem_guest_unwritten
note "tandem_guest_unwritten: $before_tandem_guest_unwritten before, $value now"
# The partner's quests stayed frozen throughout: no quest line moved.
pmark_file=$join_file pmark_line=$join_line reject_partner 'quest: own quests resumed'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
