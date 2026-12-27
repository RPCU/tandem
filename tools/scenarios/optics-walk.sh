# Through the eyes of a partner who changes clothes, then walks to and fro: nothing of its own head in the picture (the face from inside, eyelids, lips, hair), a man's V, then a woman's
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-24 (instance a) and 2026-12-26 (instance c)
# Standing, the camera is ahead of the puppet's face; walking, the puppet's
# head comes into the picture (optics2, 2026-12-24: the head's own mesh, whose
# name says nothing, was never hidden). To look at (optics-walk-BODY-*): the
# street alone.
ensure host
cmd teleport home
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
for body in ${BODY:-male female}; do
  mark
  # front, side, jacket (24 s), walk (36 to 48 s).
  peer join "$address" --mode show --show-step 12 --body "$body" --voice "$body" --look random --seed 7 --link auto
  expect 'look: entity [0-9a-f]+ dressed \(1[0-9] keys\)' 30
  expect 'comms: link with tandem-peer: [0-9] -> 3' 20
  cmd optics look tandem-peer
  expect 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
  expect 'optics: the partner.s puppet.s head hidden \([0-9]+ parts\)' 5
  for step in jacket walk; do
    expect_peer "show: $step" 40
    pause 3 # settle: the new clothes on, the walk under way
    query head optics head
    expect_value "$head" '~' '^hidden ([5-9]|[1-9][0-9]+) still shown 0$'
  done
  # The walk turns every 1.25 to 2.5 s: both ways, and at the turns.
  for n in 1 2 3 4; do
    shot "optics-walk-$body-$n"
    pause 0.7 # settle: another moment of the walk
  done
  query head optics head
  expect_value "$head" '~' '^hidden ([5-9]|[1-9][0-9]+) still shown 0$'
  cmd optics off
  expect 'optics: our own eyes again' 5
  mark
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
done
reject 'watchdog: game thread silent'
