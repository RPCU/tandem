# Shots 3 and 4 (split screen): Nova calls Rook from the phone, Rook's phone rings and Rook answers, the call's choices on both; Nova picks Trade, the trade table on both games, a katana on Nova's side and eddies on Rook's, both agree, the katana goes to Rook; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# A two-game check as well as a take: each step expects what
# pair-phone-choices and phone-trade expect (a step that fails between two
# real games is a bug, never staged).
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
SHOWCASE_PARTNER_KEYS=${SHOWCASE_PARTNER_KEYS:-link=ask}
place=${PLACE:-kabuki-east-road}
item=${ITEM:-Items.Preset_Katana_Default}
showcase_session
# Apart: Nova on the street, Rook 30 m down it (a call, not a talk).
at "$place"
# (callfix) Rook CALL_GAP (18; a4849: no ground at 28 to 30) m down the street, turned to Nova: each in the other's view
pat "$(offset "$place" "${CALL_GAP:-18}" 0 "$(spot "$place" | awk '{ print $4 + 180 }')")"
# The katana in Nova's backpack, not in its hands: what is equipped is
# never put on a table. Given and dropped as the inventory drops it, then
# picked up again (the loot's own paths: loot-drop).
mark
pmark
cmd loot drop "$item" 1
expect "loot drop: $item x1, shared true" 10
pause 2 # settle: the dropped item in the world before it is taken
cmd loot take
expect 'loot take: world item [0-9]+, true' 10
pause 3 # settle: both landed, the item log gone from Nova's screen
# (callfix) Rook's own item for the table: a Lexington, in its backpack as the katana is in Nova's
pcmd test give Items.Preset_Lexington_Default
pause 2
pcmd loot drop Items.Preset_Lexington_Default 1
expect_partner "loot drop: Items.Preset_Lexington_Default x1" 10
pause 2
pcmd loot take
expect_partner 'loot take: world item [0-9]+, true' 10
pause 3
rec_start ours partner
pause 1
phone_call
# On the call, Nova picks Trade: Rook is asked, accepts, the table opens on
# both games (the game's vendor screen as the table).
mark
pmark
cmd comms callpick Trade
expect 'holocall: Trade chosen on the call with ' 5
expect 'trade: asked Rook \(player [0-9]+\) to trade' 10
expect_partner 'trade: Nova \(player 1\) asks us to trade' 10
pause 2 # Rook's screen: Nova's request
pcmd trade accept
expect_partner "trade: accepted Nova's request" 10
expect 'trade: table open with Rook \(player [0-9]+\), apart: walking does not end it' 10
expect_partner 'trade: table open with Nova \(player 1\), apart: walking does not end it' 10
expect "trade: the table's screen is up" 10
expect_partner "trade: the table's screen is up" 10
pause 2 # the table on both screens, empty
cmd trade give "$item" 1
expect "trade: give $item x1: true" 10
expect_partner "trade: Nova's side: 1 stacks, 0 eddies" 10
pause 2 # the katana on both tables
pcmd trade give Items.Preset_Lexington_Default 1
expect_partner "trade: give Items.Preset_Lexington_Default x1: true" 10
pause 2 # the Lexington on both tables
pcmd trade money 2000
expect "trade: Rook's side: [01] stacks, 2000 eddies" 10
pause 2 # both sides filled
cmd trade agree
expect 'trade: we agree to the table' 10
pause 1
pcmd trade agree
expect_partner 'trade: we agree to the table' 10
expect 'trade: applied with Rook: gave 1 stacks and 0 eddies, took [01] stacks and 2000 eddies' 15
expect_partner 'trade: applied with Nova: gave [01] stacks and 2000 eddies, took 1 stacks and 0 eddies' 15
pause 4 # the katana Rook's now: the table closes, the game's item log on its screen
rec_stop
at_most 1 'trade: applied with'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
