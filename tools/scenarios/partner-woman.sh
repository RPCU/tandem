# A partner who plays a woman's V, seen as one: her own head, hair, body, arms and hands, none of a man's, dressed; standing, in another jacket, walking, crouched, a pistol in her hand, down, then seated in a car (BODY=male: the man's, for comparison)
# shellcheck shell=bash disable=SC2317,SC2154
# Half of all players have a woman's V, and none was ever seen as a partner:
# the two-game saves are one man's, no woman's look was ever heard, and the
# mock played a man for `--body female` (testing.md, "A mock's body"). Her
# look is the one the game's own creator starts a woman with (sim::StockLook).
# To look at (partner-woman-*), each front and side: one woman, dark skin,
# blue hair, earrings; no man's head, neck, stubble or hands; her neck and
# wrists joined to her body; one pair of feet, in her shoes; nothing bare
# that a garment covers, no garment hanging off a man's shape; the pistol in
# her hand; behind the wheel, her head under the roof.
ensure host
body=${BODY:-female}
case $body in female) hers=pwa his=pma ;; male) hers=pma his=pwa ;; *) fail "BODY=$body: female or male" ;; esac
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
mkdir -p "$out"
query armed clothes dress
peer join "$address" --mode show --show-step 9 --body "$body" --voice "$body" --look random --seed 7
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: their look \(1[0-9] keys scheduled' 30
expect 'look: entity [0-9a-f]+ dressed \(1[0-9] keys\)' 15
reject 'spawning .*Character\.TandemStandIn'
stills=0
# The parts on the body are hers: head, body and arms, by the names the
# game's own files give them (a V's head is ht_000_, an NPC's h0_000_); none
# of the other body's.
parts() {
  local part
  for part in "ht_000_${hers}__basehead" "t0_000_${hers}_base" "a0_00[01]_${hers}_base"; do
    expect "clothes: player [0-9]+'s body .*came:.* $part" 10
  done
  reject "clothes: player [0-9]+'s body .*came:.*_${his}_"
}
for step in front side jacket walk crouch crouch-side pistol pistol-side down; do
  expect_peer "show: $step" 40
  pause 3 # settle: the step's pose, clothes or weapon drawn before the picture
  shot "partner-woman-$step"
  stills=$((stills + 1))
  case $step in
  side) parts ;;
  jacket)
    # One garment changed: hers, as she says it, the rest left on.
    want=$(grep -aoE 'show: jacket: .*' "$peer_log" | tail -1 | sed 's/show: jacket: //')
    query worn clothes worn
    # shellcheck disable=SC2086 # a list of records
    [ "$(printf '%s\n' $worn | LC_ALL=C sort | grep -v Underwear_Basic)" = "$(printf '%s\n' $want | LC_ALL=C sort)" ] ||
      fail "in another jacket she wears $worn, not $want"
    ;;
  esac
done
query whole clothes body
read -r _ slots _ clothes _ count <<<"$whole"
((slots >= 3 && clothes >= 3 && count >= 8)) || fail "her body has $whole: too few parts for one dressed"
mark
pkill -x tandem-peer || true
expect 'marker: player [0-9]+ removed' 45

# ---- seated in a car ----
mark
query armed clothes dress
peer join "$address" --mode drive --drive-speed 0 --drive-radius 5 --body "$body" --voice "$body" --look random --seed 7
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "player $pid: seated in seat_front_left of player $pid.s car" 60
expect "puppet $pid: [0-9]+ frames, body \(" 15
read -r x y z < <(since | sed -nE "s/.*puppet $pid: [0-9]+ frames, body \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3/p" | tail -1)
[ -n "${z:-}" ] || fail "no position of player $pid's body in its car"
parts
# The car stands facing +Y, its driver on the -X side: from there, then from
# ahead of it.
cmd teleport "$(awk -v v="$x" 'BEGIN { print v - 2.4 }')" "$(awk -v v="$y" 'BEGIN { print v + 0.3 }')" "$z" -90
pause 3 # settle: our V on its feet, the car drawn from there
shot partner-woman-seat-side
cmd teleport "$x" "$(awk -v v="$y" 'BEGIN { print v + 4.5 }')" "$z" 180
pause 3 # settle: as above
shot partner-woman-seat-front
stills=$((stills + 2))
happened "$stills" "stills of a partner with a ${body}'s V"
reject 'watchdog: game thread silent'
