# Two games in the Glen's bought home: a partner whose record player plays is heard on ours (its music started here, once), and silent again as it stops or walks off
# shellcheck shell=bash disable=SC2317
# needs two games
# activities.md, "V's homes". The partner says it plays (`presence pretend`):
# the button itself needs a save that bought the home.
# To listen to (nothing here hears): the song by the record player, between
# "its music started here" and "its music stopped here", and only there.
ensure host
partner_join
at "-1517.99 -969.94 86.94 180"
pat "-1518.60 -971.80 86.94 180"
mark
pcmd presence pretend 64
expect "records: a partner's record player plays: its music started here" 10
pause 15 # the song, for whoever listens
happened 1 "partners' record players heard"
mark
pcmd presence pretend off
expect "records: a partner's record player is silent or far: its music stopped here" 10
pause 5 # its end, for whoever listens
# Again, the partner leaving as it plays.
mark
pcmd presence pretend 64
expect 'its music started here' 10
pat test-field
expect 'its music stopped here' 30
pcmd presence pretend off
