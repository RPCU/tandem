# As a guest in the host's world, an NCPD activity our own game finished apart: at home its people are sent away once our V is far from them, also when it loaded beside them and walks off, and nobody stands there when it comes back
# shellcheck shell=bash disable=SC2317,SC2154
# spends the game: the record applied at home changed our V (own-hustle-home).
# docs/architecture/quest-carryover.md, "A guest's own content at home". The
# activity is our nearest open one. A test game writes no save at the join, so
# home is the instance's newest save, wherever that stands: loaded within 300 m
# of the activity, its people are out and wait (said, a still); our V is then
# taken 500 m or more off, as a player who walks away.
ensure join host_world=on
allow_fallback "host entry"
mark
cmd story activity "open"
expect 'openworld: activity [0-9]+ stands on ' 10
read -r marker px py pz < <(since | grep -aoE 'openworld: activity [0-9]+ stands on .*' | tail -1 | tr -d '\r' | awk '{ print $3, $6, $7, $8 }')
note "our own open activity: $marker at $px $py $pz"
far=''
for name in niwaki-plaza test-field arasaka-park; do
  read -r x y z yaw < <(spot "$name")
  if awk -v a="$x" -v b="$y" -v c="$px" -v d="$py" 'BEGIN { exit !((a - c) ^ 2 + (b - d) ^ 2 > 500 ^ 2) }'; then
    far="$x $y $z $yaw"
    note "joining from $name"
    break
  fi
done
[ -n "$far" ] || fail "no spot 500 m from the activity"
mark
at "$far"
peer host --mode front --body male
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 20
mark
cmd quest apart
expect 'openworld: our NCPD activities run: ours lead here' 10
pause 4 # a check sees it open while ours lead
mark
cmd story own finish "$marker"
expect "own: activity $marker done by our own game apart from the host" 15
pause 6 # the record's 5 s write carries the ledger
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'home: our V.s gains given' 180
expect 'own: activity .* stands at home: ' 90
expect 'own: the people of activity .*: [1-9][0-9]* community' 10
cmd story activity "$marker"
line=$(await "openworld: activity $marker phase 0 at [0-9.]+ m" 10) || fail "no word of how far our V is from the activity"
off=$(grep -oE 'at [0-9.]+ m' <<<"$line" | awk '{ print int($2) }')
note "home: our V loaded $off m from the activity"
people_now() {
  mark
  cmd story own people
  expect 'own: people: said' 10
  since | grep -aoE 'own: people of .*' | while read -r line; do note "$1: $line"; done
}
# (mark moves on: what was sent before it is asked for from here.)
home_file=$mark_file home_line=$mark_line
within=15 # asked at the first look, off at the next
if ((off < 300)); then
  people_now "beside them"
  shot own-hustle-gone-before
  at "$far"
  within=30
  people_now "away from them"
fi
mark_file=$home_file mark_line=$home_line
expect 'own: the people of the activities done in co-op are away: [1-9][0-9]* community\(ies\) and spawner\(s\) switched off, 0 still to see to' "$within"
since | grep -aoE 'own: sent away .*' | while read -r line; do note "$line"; done
sent=$(since | grep -acE 'own: sent away ' || true)
happened "$sent" "communities and spawners sent away"
# There: nobody comes out.
mark
at "$px $py $pz" lower
pause 10 # settle: past the seconds its people take to stream in
people_now "back there"
reject 'own: [^ ]+ reads as open in this world'
reject 'own: people of [^ ]+: [1-9][0-9]* on,'
reject 'own: people of .* [1-9][0-9]* as bodies'
reject "own: people of .*not in our world's record"
shot own-hustle-gone
mark_file=$home_file mark_line=$home_line # the whole of home
reject 'watchdog: game thread silent'
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
