# A partner who plays a woman's V, seen as one: her own head, hair, body, arms and hands, none of a man's, dressed; standing, in another jacket, walking, crouched, a pistol in her hand, down, then at the wheel beside us (BODY=male: the man's, the same steps, for comparison)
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
# Crouched and at the wheel she takes our own V's poses, sent back, as a real
# partner's come: without any a puppet stands idle, whatever its stance says
# (2026-12-24; in play the pose stream never stops, and no session runs
# without it). Down she lies in the workspot that stands in for poses that
# stay upright: some 4 s after her fall, so the picture waits for it.
ensure host
body=${BODY:-female}
case $body in female) hers=pwa his=pma ;; male) hers=pma his=pwa ;; *) fail "BODY=$body: female or male" ;; esac
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
who=$([ "$body" = female ] && echo woman || echo man)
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
for step in front side jacket walk pistol pistol-side crouch crouch-side down; do
  expect_peer "show: $step" 40
  case $step in
  down)
    expect "revive: .*puppet lies down in a workspot" 8
    expect 'revive: downed puppet [0-9]+ in workspot' 5
    pause 4 # settle: it has lain down before the picture
    ;;
  *) pause 3 ;; # settle: the step's pose, clothes or weapon drawn before the picture
  esac
  shot "partner-$who-$step"
  stills=$((stills + 1))
  case $step in
  side) parts ;;
  pistol-side) pilot tools/pilot/routines/crouch.pilot ;; # for the step after
  crouch*)
    query hips lies
    [[ $hips =~ hips\ (-?[0-9.]+)\  ]] || fail "$step: no hips of the partner's puppet: $hips"
    awk -v h="${BASH_REMATCH[1]}" 'BEGIN { exit !(h > 0.25 && h < 0.75) }' || fail "$step: the partner's puppet is not crouched: $hips"
    ;;
  down) body_lies 'down' ;;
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
peer join "$address" --mode drive --drive-speed 0 --drive-radius 5 --drive-seconds 900 --echo-pose on --body "$body" --voice "$body" --look random --seed 7
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "player $pid: seated in seat_front_left of player $pid.s car" 60
expect "player $pid: in its seat seat_front_left" 15
parts
# (A seated puppet has no "frames, body" line of its own: its car's place.)
query place car player "$pid"
read -r x y z <<<"$place"
[ -n "${z:-}" ] || fail "no place of player $pid's car: $place"
# The car stands facing +Y: from ahead of it, on foot, then from the seat
# beside her, our V turned to her.
cmd teleport "$x" "$(awk -v v="$y" 'BEGIN { print v + 5 }')" "$z" 180
pause 3 # settle: our V on its feet, the car drawn from there
shot "partner-$who-seat-outside"
mark
cmd vehicle ride
expect "vehicle ride: in player $pid's car, seat seat_front_right" 10
await_value vstate = 3 15 vstate
# (From the seat our V's view stops 5 degrees short of her chest, 0.9 m off:
# within 10 she fills the picture.)
for _ in 1 2 3; do
  cmd comms aim tandem-peer
  pause 1 # settle: the view turned as far as the seat lets it
done
expect 'comms aim: ' 5
aimed=$(since | grep -aoE 'comms aim: .*' | tail -1)
note "$aimed"
expect_value "$(sed -nE 's/.*chest ([0-9.]+) degrees off.*/\1/p' <<<"$aimed")" '<=' 10
pause 1 # settle: the view still before the picture
shot "partner-$who-seat-beside"
stills=$((stills + 2))
cmd vehicle unride
expect 'vehicle ride: out' 10
happened "$stills" "stills of a partner with a ${body}'s V"
reject 'watchdog: game thread silent'
