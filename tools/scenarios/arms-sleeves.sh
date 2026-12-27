# A partner in a long coat with gorilla arms drawn: which of the arm's parts comes through the sleeve, part by part, and whether the coat put on again covers it
# shellcheck shell=bash
# (A first look: nothing is mended here yet.) To look at, 1.6 m away
# (arms-sleeves-*): `as-is`; `coat` the coat off and on again, the arms
# already out; then with parts of both forearms not drawn: `rings` the ends
# at the elbow, `inner` the inner arm too, `skin` the forearm's skin alone.
# The hands are whole in the first three.
ensure host
cmd weather mod 24h_weather_sunny
cmd test arms holster
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
peer join "$address" --mode front --body male --look random --seed 7 --arms gorilla --ahead 1.6
expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
pause 3 # settle: the arms out
aim_at_partner ours tandem-peer
mark
cmd test sleeves list
expect 'test sleeves: long true' 5
shot arms-sleeves-as-is
cmd test sleeves coat off
expect 'test sleeves: coat off true' 5
pause 1 # settle: the coat gone
cmd test sleeves coat on
expect 'test sleeves: coat on true' 5
pause 3 # settle: the coat on, the clothes fitted
shot arms-sleeves-coat
cmd test sleeves list
# On him: 1 and 2 the upper arm's skin, 14 to 17 and 13 to 16 the ends.
cmd test sleeves mask a0_005_ma__strongarms_l 1 14 15 16 17
cmd test sleeves mask a0_005_ma__strongarms_r 2 13 14 15 16
pause 1 # settle: drawn anew
shot arms-sleeves-rings
cmd test sleeves mask a0_005_ma__strongarms_l 1 2 14 15 16 17
cmd test sleeves mask a0_005_ma__strongarms_r 1 2 13 14 15 16
pause 1 # settle: drawn anew
shot arms-sleeves-inner
cmd test sleeves mask a0_005_ma__strongarms_l 1 4
cmd test sleeves mask a0_005_ma__strongarms_r 2 3
pause 1 # settle: drawn anew
shot arms-sleeves-skin
expect 'test sleeves: a0_005_ma__strongarms_r masked, 1 part' 5
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45
reject 'watchdog: game thread silent'
