# As a guest in the host's world, an NCPD activity our own game finished apart: home far from it, its people are sent away within seconds, and nobody stands there when our V comes by
# shellcheck shell=bash disable=SC2317,SC2154
# spends the game: the record applied at home changed our V (own-hustle-home).
# docs/architecture/quest-carryover.md, "A guest's own content at home". The
# activity is our nearest open one; we join from a spot 500 m or more from it,
# so that our own save (the join's) loads with its people out of our world.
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
# Far from them: at the first look or the next.
expect 'own: [1-9][0-9]* community\(ies\) and spawner\(s\) of activities done in co-op sent away, 0 still to see to' 15
sent=$(since | grep -aoE 'own: [0-9]+ community.* sent away' | awk '{ n += $2 } END { print n + 0 }')
happened "$sent" "communities and spawners sent away"
# There: nobody comes out.
mark
at "$px $py $pz" lower
pause 10 # settle: past the seconds its people take to stream in
cmd story own people
expect 'own: people: said' 10
since | grep -aoE 'own: people of .*' | while read -r line; do note "$line"; done
reject 'own: people of [^ ]+: (on,|[1-9][0-9]* of [0-9]+ entries on)'
reject 'own: people of .*[ ,][1-9][0-9]* out'
shot own-hustle-gone
reject 'watchdog: game thread silent'
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
