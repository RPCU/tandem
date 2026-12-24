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
# (the coordinator, call-1: both stood still, Nova behind a black van) Both
# walk while they phone, along the neon shops that Rook's take 1 faced
# (yaw + 180 from Nova's spot): each turned 45 degrees from the shops
# towards the way they walk (CALL_SIDE 1: to the shops' right as seen,
# -1: their left), the left stick taking them along the street at a
# stroll, the right stick looking round. Rook stops when its phone rings,
# Nova stops for the phone's menu (a held stick would move its rows), walks
# on while the call's choices are up and stops when Trade is picked.
side=${CALL_SIDE:-1}
yaw=$(spot "$place" | awk '{ print $4 }')
face=$(awk -v y="$yaw" -v s="$side" 'BEGIN { print y + 180 + 45 * s }')
at "$(offset "$place" 0 0 "$face")"
pat "$(offset "$place" "${CALL_GAP:-18}" 0 "$face")"
pause 2 # settle: both turned before the pilots take them
sx=$(awk -v s="$side" 'BEGIN { printf "%.2f", -0.22 * s }')
nova_walk=$(
  pilot_file nova-walk <<P
limit 70
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }') 0.12 0.4
stick left $sx 0.24
wait 0.5
$(ease right "$(awk -v s="$side" 'BEGIN { print 0.22 * s }')" 0 1.1)
wait 0.6
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }') 0.12 0.35
stick left 0 0
$(ease right 0 -0.3 0.5)
# (the phone's menu: no stick held while it is up, it would move its rows)
expect choice: a call.s choices shown timeout 40
$(ease right 0 0.3 0.5)
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }') 0.12 0.4
stick left $sx 0.24
$(ease right "$(awk -v s="$side" 'BEGIN { print -0.18 * s }')" 0.03 1.2)
optional expect holocall: Trade chosen timeout 20
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }') 0.12 0.35
stick left 0 0
P
)
rook_walk=$(
  pilot_file rook-walk <<P
limit 70
wait 0.3
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.6 }') 0.15 0.5
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 1.1 }') 0.26
$(ease right "$(awk -v s="$side" 'BEGIN { print -0.2 * s }')" 0.04 1.4)
wait 1.5
$(ease right "$(awk -v s="$side" 'BEGIN { print 0.3 * s }')" -0.03 1.2)
optional expect holocall: ringing from timeout 40
stick left $(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }') 0.1 0.35
stick left 0 0
wait 0.4
$(ease right 0 -0.25 0.6)
P
)
rec_start ours partner
pilot_bg partner "$rook_walk"
rook=$!
pause 0.6
pilot_bg ours "$nova_walk"
nova=$!
pause 4 # lead-in: both strolling along the shops before the phone comes up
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
wait "$nova" || true
wait "$rook" || true
at_most 1 'trade: applied with'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
