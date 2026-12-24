# As a guest: the death ledger's body, looted, then left behind until it goes: laid again on our way back, it is empty, not rolled anew
# shellcheck shell=bash disable=SC2317,SC2154
# The mock host kills a placed ganger at kabuki-market while we stand at
# vik-clinic, 870 m away; we go there (its body is laid, its loot rolled in
# our game), `ledger take` empties it as a V looting it would, we go back to
# the clinic (the body is deleted 100 m off) and there once more. On a build
# without the rule that body is laid like the first, with a new roll. Before
# that, once there and back with nobody touching it: it keeps its loot.
ensure join
at vik-clinic
read -r x y z _ <<<"$(spot kabuki-market)"
peer host --mode region --region-at "$x,$y,$z" --region-far 0 --region-walk-at -1 \
  --region-npcs 1 --region-record Character.rcr_sixthstreet_hooligan_melee1_knife_wa \
  --region-placed 4d00000001 --region-kill-at 15
expect 'in the session as player' 30
expect_peer 'region: our npc 1 died \(killer: player 1\)' 40
expect "ledger: placed npc .* died in player 1's game" 15
at kabuki-market
expect 'ledger: a body for placed npc .* \((dead|knocked out) [0-9.]+ s ago, player 1.s\) at' 20
await_report 13 'ledger: .* 1 bodies shown \(1 laid so far\)' ledger
pause 6 # settle: its loot rolled and counted, from 1 s after its fall (WatchLoot; no line says it)
reject 'ledger: the body of placed npc .* was looted here'
at vik-clinic
await_report 13 'ledger: .* 0 bodies shown' ledger
mark
at kabuki-market
expect 'ledger: a body for placed npc .* \((dead|knocked out) [0-9.]+ s ago, player 1.s\) at' 20
pause 6 # settle: its loot rolled and counted, from 1 s after its fall (WatchLoot; no line says it)
cmd ledger take
expect 'ledger: take: the body of placed npc .* held [1-9][0-9]* thing' 5
expect 'ledger: the body of placed npc .* was looted here' 5
at vik-clinic
await_report 13 'ledger: .* 0 bodies shown' ledger
at kabuki-market
expect "ledger: a body for placed npc .*, empty: our V may have looted it" 20
expect 'loot: a body our V may have looted already, .* is shown empty' 10
shot ledger-loot-again
reject 'watchdog: game thread silent'
