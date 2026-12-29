# As own-hustle-gone, with real saves: home far from the activity, its people away, saved, the save loaded, and our V comes back: nobody
# shellcheck shell=bash disable=SC2317,SC2154
# spends the game: the record applied at home changed our V (own-hustle-home).
# docs/architecture/quest-carryover.md, "A guest's own content at home". On a
# test instance only: its saves are copied aside first (saves.before-hustle)
# and put back on every way out, as pair-pillion-save does.
case "$instance:$dir" in
main:*) fail "this scenario saves: on an instance only (two-instances.md)" ;;
*/tandem-instances/*) ;;
*) fail "not an instance's game: $dir" ;;
esac
prefix="$(dirname "$dir")/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red"
saves="$prefix/Cyberpunk 2077"
kept="$prefix/saves.before-hustle"
saves_back() {
  remote "[ -d '$kept' ]" || return 0
  $game stop >/dev/null || true
  remote "mv '$saves' '$kept.done' && mv '$kept' '$saves' && rm -rf '$kept.done'" || {
    echo "  the instance's saves were not put back: they are in $kept"
    return 1
  }
  echo "  the instance's saves are as they were"
}
saves_back || fail "the copy a run before left could not be put back"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'saves_back || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
remote "rm -rf '$kept.part' && [ -d '$saves' ] && cp -aT '$saves' '$kept.part' && mv '$kept.part' '$kept'" ||
  fail "the instance's saves could not be copied aside ($saves)"
ensure join host_world=on saves=on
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
# (With real saves the join chosen makes our own world's save; the role's own join does not: hostworld-join-at-once.)
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here=$(ip -4 -o route get "$game_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
cmd coop leave
expect 'coop: left the session' 10
mark
at "$far"
peer host --mode front --body male
cmd coop join "$here:27450"
expect 'in the session as player' 30
expect 'home: in the host.s world; our V.s record begins' 60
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
expect 'own: activity .* stands at home: .* pin set done true' 90
expect 'own: the people of activity .*: [1-9][0-9]* community' 10
expect 'own: the people of the activities done in co-op are away: [1-9][0-9]* community\(ies\) and spawner\(s\) switched off, 0 still to see to' 60
since | grep -aoE 'own: sent away .*' | while read -r line; do note "$line"; done
happened "$(since | grep -acE 'own: sent away ' || true)" "communities and spawners sent away"
pause 5 # settle: past the seconds the old crash took
# Saved as the pause menu saves, and that save loaded.
asked=$SECONDS
while :; do
  mark
  cmd vehicle pillion save
  pause 1 # its answer
  if since | has 'vehicle pillion save: asked true' || ((SECONDS - asked > 60)); then break; fi
  pause 2 # a lock of a moment
done
expect 'vehicle pillion save: the game says the save was written' 90
mark
cmd test reload
expect 'campaign: a world loaded' 120
expect 'playing' 60
# (No session any more: our own content has a tick of its own at a load.)
expect 'own: our own content done in co-op stands in this world' 90
mark
at "$px $py $pz" lower
pause 10 # settle: past the seconds its people take to stream in
cmd story own people
expect 'own: people: said' 10
since | grep -aoE 'own: people of .*' | while read -r line; do note "$line"; done
expect 'own: [^ ]+ reads as done in this world' 10
reject 'own: [^ ]+ reads as open in this world'
reject 'own: people of [^ ]+: [1-9][0-9]* on,'
reject 'own: people of .* [1-9][0-9]* as bodies'
reject "own: people of .*not in our world's record"
shot own-hustle-saved
reject 'watchdog: game thread silent'
saves_back || fail "the instance's saves were not put back"
