# Continue co-op campaign (main menu): a world hosted from the co-op menu is a co-op campaign; the main menu learns its save from the saves' list and offers it first; picking it loads that save hosting, and the mock player drops in. No save is written
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#165)
ensure off campaign=open
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
gport=${TANDEM_GAME_PORT:-$([ "${TANDEM_INSTANCE:-a}" = main ] && echo 27450 || echo 27550)}
# This world, hosted as the pause menu's Host this game hosts it: a co-op
# campaign from now on.
cmd coop host
expect "session: starting as host on UDP $gport" 10
cmd coop campaign mark
expect 'campaign: this world is a co-op campaign' 10
cmd coop leave
expect 'coop: left the session' 10
# From here every line read is said after this point: the boot's own menu
# read, the first "playing", "hosting" and campaign lines answered the
# checks below while the continued save still loaded, and the mock player
# joined a game not hosting yet (twice, 2026-12-07).
mark
cmd exit menu anyway
expect 'exit: to the main menu' 15
# The main menu reads its saves, the newest (0) too: the one this world was
# loaded from is the campaign's. The read's end says what the book knows,
# learnt now or before (a world the menu loaded knows its playthrough:
# nothing left to learn); every save answered (save 0 was lost, and
# Continue co-op campaign loaded save 1).
expect 'campaign: reading the metadata of [0-9]+ save' 30
menu_up
expect 'campaign: learnt from the saves: [1-9][0-9]* co-op campaign' 30
cmd coop campaign
expect 'campaign: the co-op campaign to continue: save [0-9]+' 10
campaign_save=$(since | grep -aoE 'the co-op campaign to continue: save [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd coop menu coop
expect 'coop: main menu page coop: \[Continue co-op campaign\] \[Host a game\] \[Join a game\] \[Co-op settings\] \[More options\] \[Back\]' 15
cmd coop menu shown
expect 'coop: main menu shows page coop as built' 10
expect 'coop: main menu status: Co-op campaign: level [0-9]+' 10
shot coop-continue-campaign-menu
mark
cmd coop pick continue co-op campaign
expect "coop: main menu: continuing the co-op campaign: save $campaign_save " 10
loaded 'campaign: a world loaded at [0-9.]+ s of playthrough time, playthrough [^n]' 120
expect "session: starting as host on UDP $gport" 30
expect "hosting on UDP $gport" 10
expect 'campaign: this world is a co-op campaign \(playthrough [^n]' 10
# In the session ("playing (solo)" is a world without one).
expect '\[script\] playing.?$' 120
# Hosting alone changes nothing; then the mock player drops in.
pause 10 # settle: 10 s hosting alone, in which the host must not fail
reject 'coop notice: .*\[Session-HostFailed\]'
peer join "$game_ip:$gport" --mode front --body male
expect 'joined \(player [0-9]+' 30
expect_peer 'in the session' 20
shot coop-continue-campaign
# What this test added, taken back: this world is no campaign of the tests.
cmd coop campaign unmark
expect 'campaign: this world is no longer a co-op campaign' 10
