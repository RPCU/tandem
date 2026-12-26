# A partner's own face and body: a woman's V then a man's, each with the shape of the creator's corpo preset, then another as after a mirror, put on in place; never the default one, nor the first left under the second
# shellcheck shell=bash disable=SC2317,SC2154
# players.md: the shape chosen at the V's creation (eyes, nose, mouth, jaw,
# ears, breast size) goes with the look.
# To look at (partner-face-woman-1, -2, partner-face-man-1, -2): the same V in
# the same clothes, hair and skin, two clearly different faces (jaw and nose
# above all); eyes, brows, lashes and teeth
# still in their places, no hole at the neck, no skin through her jacket.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
mkdir -p "$out"
faces=0
# face WHO BODY SHAPE THEN: one partner, its two faces.
face() {
  local who=$1 body=$2 shape=$3 then=$4
  mark
  # (Seed 21: no hat, no glasses.)
  peer join "$address" --mode front --ahead 1.1 --body "$body" --look random --seed 21 --shape "$shape" --shape-then "$then" --shape-at 20
  expect 'joined \(player [0-9]+' 20
  expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 30
  expect "player [0-9]+: their shape:.* nose h[0-9]+2" 5
  expect 'player [0-9]+: shown [0-9.]+ s after its look' 10
  pause 4 # settle: the face's own parts loaded, the picture taken before the change
  shot "partner-face-$who-1"
  mark
  expect_peer 'shape change: [0-9]+ region' 30
  expect "player [0-9]+: their shape:.* jaw h[0-9]+4" 10
  # Her chosen breast size is a bare chest's: under a shirt and a jacket the
  # big one came through both (research appearance.md §13.519).
  reject "player [0-9]+: their shape:.* breast"
  pause 2 # settle: the new shape drawn
  shot "partner-face-$who-2"
  # In place: no new body for a face alone.
  reject 'their look changed: its body built again for it'
  faces=$((faces + 2))
  mark
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
face woman female creator 'eyes=3,nose=4,mouth=18,jaw=2,ear=5,breast=0'
face man male 'eyes=8,nose=18,mouth=1,jaw=3,ear=4' 'eyes=16,nose=2,mouth=14,jaw=19,ear=12'
reject 'engine: .*look shape off'
happened "$faces" 'faces put on a partner'
reject 'watchdog: game thread silent'
