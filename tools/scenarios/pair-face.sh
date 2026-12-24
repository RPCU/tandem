# Two games: each V's own face, as chosen at its creation, is on its puppet in the other game: the same regions and targets on both sides
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# partner-face shows made up faces; this one reads each game's own V.
# To look at: pair-face (and -partner): the partner's face beside what that
# player sees of its own V in a mirror or the inventory.
ensure host
partner_join
# ours LOG: the last shape that game read of its own V, a region and target a line.
own() { grep -aoE 'look: our shape: .*' <<<"$1" | tail -1 | sed 's/look: our shape: //; s/, /\n/g' | tr -d '\r' | LC_ALL=C sort; }
# seen LOG: the shape given to the other V's puppet.
seen() { grep -aoE 'player [0-9]+: their shape:.*' <<<"$1" | tail -1 | sed -E 's/.*their shape: //; s/([^ ]+ [^ ]+) /\1\n/g' | tr -d '\r' | LC_ALL=C sort; }
expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 60
expect_partner 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 60
pause 2 # settle: both shapes given and said
synced
psynced
regions=0
for side in ours theirs; do
  if [ "$side" = ours ]; then
    said=$(own "$(run_lines)")
    shown=$(seen "$(psince)")
  else
    said=$(own "$(psince)")
    shown=$(seen "$(run_lines)")
  fi
  [ -n "$said" ] || fail "$side: that game never said its own V's shape"
  if [ "$said" = "the default" ]; then
    [ -z "$shown" ] || fail "$side: a V of the default shape was given '$shown'"
    note "$side: a V of the default shape"
    continue
  fi
  [ "$said" = "$shown" ] || fail "$side: that V is '$said', its puppet '$shown'"
  regions=$((regions + $(wc -l <<<"$said")))
  note "$side: $(tr '\n' ',' <<<"$said")"
done
read -r x y z yaw <<<"$(spot test-field)"
at "$x $y $z ${yaw:-0}"
pat "$(awk -v x="$x" -v a="${yaw:-0}" 'BEGIN { print x - sin(a * atan2(0, -1) / 180) * 1.2 }') $(awk -v y="$y" -v a="${yaw:-0}" 'BEGIN { print y + cos(a * atan2(0, -1) / 180) * 1.2 }') $z $(awk -v a="${yaw:-0}" 'BEGIN { print a + 180 }')"
pause 3 # settle: both Vs on their feet, face to face
shotpair pair-face
reject 'engine: .*look shape off'
reject_partner 'engine: .*look shape off'
happened "$regions" "regions of our own Vs' shapes, on both games"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
