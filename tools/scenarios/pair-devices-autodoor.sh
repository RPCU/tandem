# Two games: an automatic door opens for the partner's V coming up to it, on both games, and shuts on both once the partner is gone from it
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: DEVICES_AT (a fixture or "X Y Z": a spot 12 to 40 m from an
# automatic door, far enough that it does not open for our own V; unset:
# found in game, find_spot autodoor 12 40).
# To look at and listen to: the door slides open with its sound on both
# screens as the partner's V reaches it (ours shows its puppet there), and
# slides shut on both after the partner walks off.
ensure host
at_device DEVICES_AT autodoor 12 40
partner_join
spot=$found
mark
cmd device near autodoor
line=$(await 'devices: nearest autodoor [0-9a-f]+ [A-Za-z]+ at [0-9.]+ m: ' 10) || fail "no automatic door within 200 m"
[[ $line =~ nearest\ autodoor\ ([0-9a-f]+)\ ([A-Za-z]+)\ at ]] || fail "unreadable: $line"
door=${BASH_REMATCH[1]}
note "the door: $door ${BASH_REMATCH[2]}"
[[ $line != *open* ]] || fail "the door is open before anyone comes: $line"
read -r x y z <<<"$spot"
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
mark
pmark
# The partner's V at the door: its own game's door opens for it, and asks
# the host; ours opens with it. Our door by its entity: "goto autodoor"
# takes only unlocked ones there, so a door locked in the partner's world
# was never reached and the check below could not see it (2026-11-29).
pcmd device goto "$door"
expect_partner "devices: at $door $door " 10
# Locked in the partner's world, it opens for nobody there: said, not
# waited for.
! psince | has -E "devices: at $door $door [A-Za-z]+: .*, ([a-z]+\+)*(locked|sealed)" ||
  fail "the door $door is locked or sealed in the partner's world: $(psince | grep -oE "devices: at $door $door .*" | tail -1)"
expect_partner "devices: $door [A-Za-z]+ changed here \\([a-z]+, [a-z+]*open[a-z+]*, value -?[0-9]+\\): asked of the host" 10
expect "devices: player [0-9]+ operated $door" 10
await_value open '~' '^[a-z]+, open' 12 device "$door" state
mark
cmd device near autodoor
expect "devices: nearest autodoor $door [A-Za-z]+ at [0-9.]+ m: [a-z]+, [a-z+]*open" 10
shot pair-autodoor-open
compare devices "$door"
# The partner walks off (back beside our V): its door shuts itself, and
# ours shuts itself once the partner's puppet left its doorway (each game's
# own closing: the partner asks for none, devices::ClosesItself).
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
# Shut by itself (its flags no longer begin with "open"), 8 s and more.
await_value shut '~' '^[a-z]+, [^o]' 18 device "$door" state
mark
pmark
cmd device near autodoor
line=$(await "devices: nearest autodoor $door " 10) || fail "the door is not followed any more"
[[ $line != *open* ]] || fail "still open on our game after the partner left it: $line"
pcmd device near autodoor
expect_partner "devices: nearest autodoor $door " 10
reject_partner "devices: nearest autodoor $door [A-Za-z]+ at [0-9.]+ m: [a-z]+, [a-z+]*open"
shot pair-autodoor-shut
compare devices "$door"
reject_partner "devices: $door [A-Za-z]+ changed here \\([a-z]+, (plain|locked|indestructible|invulnerable)[a-z+]*, value -?[0-9]+\\): asked of the host"
reject 'watchdog: game thread silent'
