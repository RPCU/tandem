# Two games: an officer and a passer-by our game runs see the partner's V commit a crime: the star is the partner's, once, never ours; a call that names nobody is nobody's star
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# police.md, "Crimes: the game's own checks" (#1315, #1321). The crime is the
# game's own stimulus, sent from the partner's puppet straight to our NPC
# (police deed: a hit seen, for an officer a crime): how the NPC takes it is the game's. The passer-by's call is
# made as its behaviour makes it (police call): one that walks to a phone by
# itself cannot be had on demand, so that step is not judged here.
officer=Character.prevention_police_shotgun_wa
civilian=Character.HomelessMan
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
at test-field
# In front of our NPC, which comes 6 m ahead of our V and faces as it does: a
# passer-by reacts only to what it faces.
pat "$(awk -v x="$x" -v y="$y" 'BEGIN { print x + 1, y + 11 }') $z $yaw"
# our_npc VAR RECORD: one spawned ahead of our V, its session id (within 3 m
# of that place: the street has passers-by of the same record).
our_npc() {
  local _spots='' _
  cmd npc spawn 1 "$2"
  expect 'npc spawn: 1 gangers ahead' 5
  for _ in $(seq 1 20); do
    npc_spots _spots ours "$x $(awk -v y="$y" 'BEGIN { print y + 6 }') $z" 3 "$2"
    [ -z "$_spots" ] || break
    sleep 0.5
  done
  [ -n "$_spots" ] || fail "no $2 of ours came"
  printf -v "$1" '%s' "$(head -1 <<<"$_spots" | cut -d' ' -f1)"
}
# ---- a passer-by that saw nobody calls the police ----
npc=''
our_npc npc "$civilian"
pause 11 # settle: time-based: past the 10 s an act of either V counts
mark
pmark
cmd police call "$npc"
expect "police test: npc $npc called the police: not on our V" 5
expect "calls the police on nobody we can name: nobody's star" 5
pause 5 # settle: time-based: a star would come at once
psynced
reject 'police: our V gets heat'
reject_partner 'police: our V gets heat'
# ---- it saw the partner's V, and calls ----
mark
pmark
cmd police deed "$npc" "$pid"
expect "police test: npc $npc sees a crime of player $pid \(puppet here: true\)" 5
# Whether it takes fright is the game's own answer: none is nothing to judge.
saw=0
for _ in $(seq 1 10); do
  cmd police saw "$npc"
  synced
  saw=$(since | grep -cE "police test: npc $npc fights .* (Panic|Flee|WalkAway|Surrender) to player $pid," || true)
  [ "$saw" = 0 ] || break
  sleep 1
done
note "$(since | grep "police test: npc $npc fights " | tail -1 | sed 's/.*police test: //')"
happened "$((saw > 0))" "passers-by that took fright at the partner's V"
cmd police call "$npc"
expect "calls the police on player $pid" 5
expect_partner "police: crime seen by the area's owner: kind 1" 10
expect_partner 'police: our V gets heat \(' 10
reject 'police: our V gets heat'
cmd npc spawn clear
pcmd police calm
expect_partner 'police: our wanted level 0 ' 60
expect "police: player $pid wanted level [1-5] -> 0" 15
# ---- an officer sees it, and turns ----
our_npc npc "$officer"
pause 11 # settle: time-based: past the 10 s an act of either V counts
mark
pmark
cmd police deed "$npc" "$pid"
expect "police test: npc $npc sees a crime of player $pid \(puppet here: true\)" 5
# Whether it fights is the game's own answer: none is nothing to judge.
turned=0
for _ in $(seq 1 10); do
  cmd police saw "$npc"
  synced
  turned=$(since | grep -c "police test: npc $npc fights player $pid " || true)
  [ "$turned" = 0 ] || break
  sleep 1
done
note "$(since | grep "police test: npc $npc fights " | tail -1 | sed 's/.*police test: //')"
happened "$((turned > 0))" "officers that fought the partner's V for what they saw"
expect "police: our officer $npc turned on player $pid for what it saw their V do" 5
expect_partner "police: crime seen by the area's owner: kind 2" 10
expect_partner 'police: our V gets heat \(' 10
pause 10 # settle: time-based: a second word would come within these
psynced
told=$(since | grep -c "police: our officer .* turned on player $pid" || true)
[ "$told" = 1 ] || fail "the partner's game was told $told times of one deed"
reject 'police: our V gets heat'
shot pair-police-blame
pshot pair-police-blame-partner
pcmd police calm
cmd npc spawn clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
