# Two games: the partner's V takes down one of our world's gangers, then a passer-by, for good, by the game's own grab and kill: each is its kill on both games, paid to it once; the passer-by's death is its star, once; our V gets neither the kill, nor its pay, nor a star
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# combat.md §13.563, progression.md "XP rules": the takedown's effect kills in
# the local V's name, on each game: on the partner's that is right (it pays its
# V and gives it the star before our word comes), on ours it is not. Whether
# the partner's copy did die of its own effect is told by the order of its log:
# its pilot asks the copy's health the moment it is down, and our word for its
# death (`npcs: proxy N died`) waits for the end of the animation. Not so, the
# partner's pay rests on whom our game names.
# Runs on a build older than polish-taken-by too (587a563d9): the red is then
# the fault itself, `killer: player 1` and our V's star.
ganger=Character.rcr_sixthstreet_hooligan_melee1_knife_wa # neutral to a V at the field
passer=Character.HomelessMan
ensure host
partner_join
pid=$(since | grep -aoE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
mkdir -p "$out"

# our_npc VAR RECORD: one spawned 6 m ahead of our V, its session id.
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

# routine RECORD NPC: grab, then the kill from the hold: what the prompts
# queue on V (StartTakedownEvent), the game's moves with their animations.
routine() {
  cat <<EOF
limit 120
needs veh == 0
sim npc neutral 0 6
act target nearest 8 $1
check tid != 0
press b
optional until crouch == 1 timeout 1.5
if crouch == 0
  press b 0.5
end
until crouch == 1 timeout 3
walk target within 1.6 pace walk timeout 30
act takedown grab
until takedown != 0 timeout 6
wait 2
act takedown kill
wait 0.4
cmd test query busy
until tdead == 1 timeout 15
cmd test query npc $2 health
wait 0.6
cmd test query xp
cmd test query cred
until takedown == 0 timeout 15
if crouch == 1
  press b
end
EOF
}

# said WHAT: the partner's last answer to a query before our word for the
# death of $npc (empty: none).
said() {
  psince | tr -d '\r' | awk -v what="test query: $1 = " -v end="npcs: proxy $npc died" '
    index($0, end) { exit }
    { at = index($0, what); if (at) v = substr($0, at + length(what)) }
    END { print v }'
}

# takes_down RECORD WHAT HEAT: the partner's V takes one down; HEAT: the stars
# it is worth (0, 1).
takes_down() {
  local record=$1 what=$2 heat=$3 fell='' own=no lines worth stars
  local xp0 cred0 money0 stars0 pxp0 pcred0 pmoney0 pstars0
  local xp1 cred1 money1 stars1 pxp1 pcred1 pmoney1 pstars1 pxp_own pcred_own
  at test-field
  # 2 m behind it, turned as it is.
  pat "$x $(awk -v y="$y" 'BEGIN { print y + 4 }') $z $yaw"
  npc=''
  our_npc npc "$record"
  await_pvalue copied '>' 0 20 npc "$npc" health
  query xp0 xp
  query cred0 cred
  query money0 money
  query stars0 wanted
  pquery pxp0 xp
  pquery pcred0 cred
  pquery pmoney0 money
  pquery pstars0 wanted
  mark
  pmark
  routine "$record" "$npc" >"$out/takedown-$npc.pilot"
  pgame pilot run "$out/takedown-$npc.pilot" >"$out/pilot-$npc.log" 2>&1 ||
    note "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-$npc.log" | tail -2 | tr '\n' ' ')"
  await "takedowns: player $pid asks takedown on $npc: accepted" 5 >/dev/null || true
  lines=$(since | grep -acE "takedowns: player $pid asks takedown on $npc: accepted" || true)
  happened "$lines" "lethal takedown of $what by the partner's V, asked and accepted"
  fell=$(await "npcs: $npc died \(killer: player [0-9]+\)" 20 || true)
  expect_partner "npcs: proxy $npc died" 20
  pause 4 # settle: a reward, a second one too were there one, is given by a queued event
  query xp1 xp
  query cred1 cred
  query money1 money
  query stars1 wanted
  pquery pxp1 xp
  pquery pcred1 cred
  pquery pmoney1 money
  pquery pstars1 wanted
  pquery worth npc "$npc" bounty

  # ---- what both games say ----
  [[ $(said "npc $npc health") =~ ^0(\.0+)?$ ]] && own=yes
  pxp_own=$(said xp) pcred_own=$(said cred)
  note "$what, killer on our game: ${fell##*npcs: }"
  note "$what, killer on the partner's: $(psince | tr -d '\r' | grep -aoE "npcs: proxy $npc died.*" | tail -1)"
  note "$what, the partner's copy dead by its own effect: $own; in the animation's workspot: $(said busy)"
  note "$what, partner: XP $pxp0 -> ${pxp_own:-?} (before our word) -> $pxp1, street cred $pcred0 -> ${pcred_own:-?} -> $pcred1 (bounty's: $worth), eddies $pmoney0 -> $pmoney1, stars $pstars0 -> $pstars1"
  note "$what, ours: XP $xp0 -> $xp1, street cred $cred0 -> $cred1, eddies $money0 -> $money1, stars $stars0 -> $stars1"
  note "$what, heat: ours: $(since | grep -aoE 'police: our V gets heat \([A-Za-z]+\)' | tr '\n' '|'), partner: $(psince | grep -aoE 'police: our V gets heat \([A-Za-z]+\)' | tr '\n' '|')"
  [ "$own" = yes ] || note "$what: the partner's pay rests on whom our game names"

  # ---- the kill is the partner's ----
  expect "npcs: $npc died \(killer: player $pid\)" 2
  # Its pay: the street cred drawn for that body and no more, and nothing added
  # by our word where its own effect had killed it.
  # (What a passer-by is worth alone was never measured: its pay is noted.)
  if [ "$heat" = 0 ]; then
    expect_changed "$pxp0" "$pxp1" up
    expect_changed "$pcred0" "$pcred1" up
  fi
  if ! numeric "$worth"; then
    note "its bounty not told ('$worth'; no such query before polish-helper-xp): the street cred is not held to it"
  elif [ "$pcred1" != "$pcred0" ]; then
    expect_value "$((pcred1 - pcred0))" = "$worth"
  fi
  if [ "$own" = yes ] && [ "${pxp_own:-$pxp0}" != "$pxp0" ]; then
    expect_changed "$pxp_own" "$pxp1" same
    expect_changed "$pcred_own" "$pcred1" same
  fi
  # Its star.
  stars=$(psince | grep -acE 'police: our V gets heat \(' || true)
  expect_value "$stars" = "$heat"
  expect_value "$pstars1" = "$((pstars0 + heat))"

  # ---- our V did nothing: no star, no eddies, a helper's share at most ----
  reject 'police: our V gets heat'
  expect_value "$stars1" = "$stars0"
  expect_changed "$money0" "$money1" same
  if since | has -E "npcs: npc $npc brought down by player $pid: our V paid"; then
    note "our V was paid a helper's share"
  else
    expect_changed "$xp0" "$xp1" same
    expect_changed "$cred0" "$cred1" same
  fi
  cmd npc spawn clear
}

# (Every check of both read: an older build fails some of the first's.)
soft takes_down "$ganger" 'a ganger' 0
soft takes_down "$passer" 'a passer-by' 1
pcmd police calm
expect_partner 'police: our wanted level 0 ' 60
cmd police calm
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
