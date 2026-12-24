# A partner joins three times: left alone, with our pause menu opened as its look is put on, and with the menu opened two seconds later. What of its body and clothes is there before, under and after the menu, each part logged as it comes; dressed again within 10 s of the menu closing, as the one left alone was
# shellcheck shell=bash disable=SC2317,SC2154
# F92 (0.5.0): a partner stood naked and bald under a pause menu opened a
# quarter of a second after its look was put on (2026-12-24); after the menu
# there was no picture.
# To look at: partner-dressed-alone, then -soon-* and -waited-* with -menu (a
# second under the menu), -menu-late (eight more), -closed (as it closes) and
# -end: nobody in the picture, or the partner whole: never without its clothes
# or hair (hidden until they are on: scripts/tandem/Dressing.reds).
ensure host
mkdir -p "$out"
early=0

# joins: a new partner, the parts of its body watched from its first frame.
joins() {
  mark
  query armed clothes dress
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body male --look random --seed 7
  expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 40
}
# leaves: without a goodbye, its puppet gone with it.
leaves() {
  mark
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}

joins
pause 10 # settle: dressed whatever it takes; the watch's lines say when each part came
expect 'player [0-9]+: shown [0-9.]+ s after its look \(its clothes on\)' 1
query whole clothes body
query worn clothes worn
[ "$whole" != "slots 0 clothes 0 parts 0" ] || fail "left alone for 10 s, the partner has no body at all"
shot partner-dressed-alone
leaves

for when in soon waited; do
  joins
  [ "$when" = soon ] || pause 2 # settle: the menu two seconds after the look, the other half of the comparison
  $game key 1 >/dev/null
  expect 'pause: our pause menu opened, pausing everyone' 12
  pause 1 # settle: the menu drawn
  query under clothes body
  shot "partner-dressed-$when-menu"
  pause 8 # settle: does anything more come while the world stands still
  query late clothes body
  shot "partner-dressed-$when-menu-late"
  [ "$under" = "$whole" ] || early=$((early + 1))
  $game key 1 >/dev/null
  expect 'pause: our pause menu closed' 10
  query closed clothes body
  shot "partner-dressed-$when-closed"
  start=$SECONDS
  end=$closed
  while [ "$end" != "$whole" ] && ((SECONDS - start < 10)); do
    pause 0.5
    query end clothes body
  done
  expect 'player [0-9]+: shown [0-9.]+ s after its look \(its clothes on\)' 5
  query wears clothes worn
  shot "partner-dressed-$when-end"
  note "menu $when: under it '$under', then '$late'; as it closed '$closed'; at the end '$end'"
  [ "$wears" = "$worn" ] || fail "menu $when: the partner wears $wears, not $worn"
  [ "$end" = "$whole" ] || fail "menu $when: 10 s after the menu closed the partner has '$end', '$whole' left alone"
  leaves
done
happened "$early" 'menus opened before the partner had all its clothes on'
reject 'watchdog: game thread silent'
