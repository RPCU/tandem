# A guest who had done the host's quest is paid its XP and eddies once, never its items: a reward of a known worth paid as it is and from a copy, the game's rewards with items copied without them, then a mock host's quest our V had done at home
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/quest-carryover.md, "Edge cases, ruled" (HelperPay.reds;
# whose pay it is: core carry::Ledger, tests/carryover_test.cpp). The worths
# are the game's own (2.51's TweakDB): mq304_reward is 8000 eddies, XP and
# street cred, the same for every V; q001_reward, which this scenario gave
# first, is 0 of each and proved nothing (2026-12-26).
known=QuestRewards.mq304_reward
ensure join quest_freeze=on
# The ledger as our save has it: a quest helped is paid once, for good.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
mark
# The control: a reward with no item, given as it is.
query money0 money
query xp0 vitem xp Level
query cred0 vitem xp StreetCred
cmd story helper own "$known"
expect "helper pay: gave $known, itself, worth something" 5
sleep 2 # settle: XP is an event on V, no line says it was paid
query money1 money
query xp1 vitem xp Level
query cred1 vitem xp StreetCred
expect_changed "$money0" "$money1" +8000
expect_changed "$xp0" "$xp1" up
expect_changed "$cred0" "$cred1" up
# The same from a copy made at run time: as much of each.
cmd story helper copy "$known"
expect "helper pay: gave $known, a copy, worth something" 5
sleep 2 # settle: as above
query money2 money
query xp2 vitem xp Level
query cred2 vitem xp StreetCred
expect_changed "$money1" "$money2" +8000
expect_changed "$xp1" "$xp2" up
expect_changed "$cred1" "$cred2" up
# The game's rewards with items: a copy without them, the original whole.
cmd story helper
expect 'helper pay: [0-9]+ rewards, ([1-9][0-9]*) with items: \1 copied without them, XP and eddies kept, the originals whole' 20
item() { since | grep -oE "helper pay: .* $1: [0-9]+ of its item held" | tail -1 | sed 's/.*: \([0-9]*\) of.*/\1/'; }
cmd story helper item held
expect 'helper pay: .* held: [0-9]+ of its item held' 5
held=$(item held)
cmd story helper item copy
expect 'helper pay: .* copy: [0-9]+ of its item held' 5
expect_value "$(item copy)" = "$held"
cmd story helper item itself
expect 'helper pay: .* itself: [0-9]+ of its item held' 5
expect_changed "$held" "$(item itself)" up
# A host's quest our V had done at home: found in our own journal.
cmd story dump
expect 'story dump: [0-9]+ entries' 20
quest=$(since | grep -oE 'story dump: [0-9]+ 3 gameJournalQuest ' | head -1 | awk '{ print $3 }')
[ -n "$quest" ] || fail 'no verdict: no quest of our journal is done on this save'
mkdir -p "$out"
printf '2 snapshot %s:2\n6 reward %s %s\n14 reward %s %s\n' "$quest" "$known" "$quest" "$known" "$quest" >"$out/helper-pay.story"
query money3 money
mark
peer host --mode idle --body male --story "$out/helper-pay.story"
expect 'in the session as player' 30
expect "reward: helped with .* \\(quest $quest\\), a quest we finished alone: its XP and eddies, no items" 40
expect 'coop notice: .*\[Reward-Helped\]' 5
happened 1 "host's reward for a quest our V had done"
sleep 2 # settle: as above
query money4 money
expect_changed "$money3" "$money4" +8000
# The host plays its end again: not a second time.
expect 'reward: .* already given in co-op' 30
sleep 2 # settle: as above
query money5 money
expect_changed "$money4" "$money5" same
reject 'helper pay \[|degraded: fallback helper pay'
reject 'watchdog: game thread silent'
mark
pkill -x tandem-peer
expect 'session ended' 60
# Our V as our save has it again for the next scenario.
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
