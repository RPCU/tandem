# Two games, friendly fire on, the kinds a gun does not show: our V's own grenades at the partner's feet (a blast, then a fire that burns and ends, no star), the burn a weapon leaves on them against the same one on V alone, chain lightning that jumps from an enemy beside them to another and not to them, a Mantis Blades leap whose blow stays on the enemy leapt at
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Each case is tried and judged whatever the others say. A case whose
# occasion did not come (no blast near them, no arc, no leap) misses with
# "nothing to judge": never a pass.
allow_fallback "hit shown by twitch"
ensure host
at test-field
partner_join
expect_partner "outcomes: the host's rules: friendly fire on" 20
cmd god immortal
expect 'god immortal: immortal true' 5
pcmd god immortal
expect_partner 'god immortal: immortal true' 5
mkdir -p "$out"
read -r x y z _ <<<"$(spot test-field)"
staged

sent="outcomes: our hit \(type [0-9]+\) on player [0-9]+'s puppet: .*sent to their game"
landed="outcomes: player [0-9]+'s area effect on our V: "
tick="combat: player [0-9]+'s effect on our V ticks: [0-9.]+ damage"

# there DX DY: the partner's V so far from our V's spot, facing it.
there() { pat "$(awk -v x="$x" -v y="$y" -v dx="$1" -v dy="$2" -v z="$z" 'BEGIN { print x + dx, y + dy, z, 180 }')"; }
# play NAME ROUTINE LOOK [PULL]: the pilot's routine, LOOK at its "# LOOK",
# PULL at its "# PULL". (The gadget button is the middle mouse button.)
play() {
  local name=$1 routine=$2
  awk -v look="$3" -v pull="${4:-}" '/^ *# LOOK$/ { print look; next } /^ *# PULL$/ { print pull; next } { print }' \
    "tools/pilot/routines/$routine.pilot" >"$out/$name.pilot"
  $game pilot run "$out/$name.pilot" --keys rb=mouse2 >"$out/pilot-$name.log" 2>&1 ||
    note "$name: the pilot: $(grep -E 'FAIL|WARN' "$out/pilot-$name.log" | tail -2 | tr '\n' ' ')"
}
# ticked: how many ticks of a partner's effect the partner's V took since pmark,
# and the damage they took in all.
ticked() {
  psynced
  psince | tr -d '\r' | sed -nE "s/.*combat: player [0-9]+'s effect on our V ticks: ([0-9.]+) damage.*/\1/p" |
    awk '{ n++; sum += $1 } END { printf "%d %.1f", n, sum }'
}
# burnt_out COUNT DAMAGE: waits until 3 s bring no tick more (25 s at most).
burnt_out() {
  local _was='' _now='' _start=$SECONDS _over=''
  while ((SECONDS - _start < 25)); do
    _was=$(ticked)
    pause 3 # settle: time-based: a tick comes every quarter or half second while it burns
    _now=$(ticked)
    if [ "$_was" = "$_now" ]; then
      _over=1
      break
    fi
  done
  read -r "$1" "$2" <<<"$_now"
  [ -n "$_over" ] || miss "the partner still burns after 25 s: ${_now% *} ticks"
}

# ---- 1. our V's own grenades at the partner's feet ----
# Thrown into a body, a grenade knocks it first (`grenade_collides_NPC`, a hit
# of 5 by this attack) and bounces off: no blast, and read as one on 2026-12-27.
knock='<TDBID:EB73C8BE:1A>'
# blast_hits: our hits on the partner since the mark, but the knock.
blast_hits() { since | grep -aE "$sent" | grep -avF "$knock" || true; }
grenade() {
  local name=$1 item=$2 aim try before after stars calm got='' count damage near='' radius=''
  at test-field
  # Near enough that where it rolls in its second is still beside them (its
  # blast reaches 3 m and more).
  there 0 3
  cmd god heal
  pcmd god heal
  cmd test gadget "$item"
  expect "test gadget: $item on the gadget button, in the bag true, the button restricted false" 10
  query stars wanted
  pquery before health
  # Short of them, not to hit their legs; then shorter.
  for aim in 1.8 1.2 0.8; do
    mark
    pmark
    play "grenade-$name" throw-gadget "act look $x $(awk -v y="$y" -v m="$aim" 'BEGIN { print y + m }') $z 3"
    try=$aim
    pause 3 # settle: time-based: its fuse, 2 s at most
    synced
    read -r near radius < <(since | sed -En 's/.*our grenade [0-9]+ went off ([0-9.]+) m from player [0-9]+, its radius ([0-9.]+) m.*/\1 \2/p' | tail -1) || true
    note "$name grenade aimed $aim m ahead: it went off ${near:-?} m from the partner, its radius ${radius:-?} m; $(blast_hits | grep -c .) hit(s) of its blast on them"
    got=$(blast_hits | tail -1)
    [ -z "$got" ] || break
  done
  shotpair "pair-friendly-fire-rest-$name"
  if [ -z "$got" ]; then
    if awk -v d="${near:-99}" -v r="${radius:-0}" 'BEGIN { exit !(d + 0.5 < r) }'; then
      miss "$name grenade: it went off $near m from the partner, its radius $radius m, and struck them not at all"
    else
      miss "$name grenade: nothing to judge, none of three thrown went off near the partner (its log: $out/pilot-grenade-$name.log)"
    fi
    return 0
  fi
  happened 1 "$name grenade of our V's went off ${near:-?} m from the partner (aimed $try m ahead)"
  expect "$sent" 5
  expect_partner 'combat: npc hit applied to our V: [1-9]' 5
  if [ "$name" = incendiary ]; then
    expect_partner "$tick" 5
    burnt_out count damage
    note "incendiary: the partner burnt for $count tick(s), $damage damage in all, and no more"
    expect_value "$count" '>=' 5
  fi
  pquery after health low
  expect_changed "$before" "$after" down
  query calm combat
  expect_value "$calm" = calm
  query after wanted
  expect_value "$after" = "$stars"
}

# ---- 2. what a weapon leaves burning ----
# A gun's own burn or poison rate never takes on a V, from anyone (vanilla
# ApplyStatusEffectByApplicationRate returns at a player): what does is an
# attack that carries its effect itself: the fire blast of Johnny's pistol,
# its quick melee (BaseStatusEffect.Burning), TweakDB id 0x115149eb60.
burn() {
  local gun=Items.Preset_Silverhand_3516 attack=74378242912 full before burnt alone count damage share cap low taken got=''
  at test-field
  there 0 12
  # Alone's measure: an enemy's hit with the same attack on our own V.
  cmd npc hostile clear
  cmd npc hostile puppets
  expect 'npc hostile: .* spawning \(true\)' 10
  pause 3 # settle: the ganger's body spawned
  cmd god heal
  query before health
  mark
  cmd npc hostile burn "$attack"
  expect 'npc hostile burn: .* sets our V on fire' 5
  pause 11 # settle: time-based: the fire's 8 s
  query burnt health low
  cmd npc hostile clear
  alone=$(awk -v a="$before" -v b="$burnt" 'BEGIN { printf "%.1f", a - b }')
  # The same from our V at the partner.
  cmd test give "$gun"
  expect "test give: $gun given" 10
  there 0 1.5
  pcmd god heal
  pquery full health points
  pquery low health # (its lowest from here on: health low)
  for _ in 1 2 3; do
    aim_at_partner ours
    mark
    pmark
    play burn quick-melee ''
    got=$(pawait "$tick" 4 || true)
    [ -z "$got" ] || break
  done
  if [ -z "$got" ]; then
    expect "$sent" 1
    miss "a weapon's burn: nothing to judge, three fire blasts left none on the partner"
    return 0
  fi
  burnt_out count damage
  share=$(awk -v d="$damage" -v f="$full" 'BEGIN { printf "%.1f", d / f * 100 }')
  happened "$count" "tick(s) of our V's fire blast on the partner"
  # The attack and its fire together: one hit's share at most (what the game
  # gives a V to take of one hit, by difficulty), all of it when the same attack
  # takes more than that from a V alone.
  cap=$(psince | tr -d '\r' | sed -nE 's/.*its attack may take ([0-9.]+) in all.*/\1/p' | tail -1)
  cap=$(awk -v c="${cap:-0}" -v f="$full" 'BEGIN { printf "%.1f", c / f * 100 }')
  pquery low health low
  taken=$(awk -v l="$low" 'BEGIN { printf "%.1f", 100 - l }')
  note "a weapon's burn: $count ticks, $damage of the partner's $full points, $share %; with its blow $taken %, of $cap % at most; on V alone the same attack took $alone %"
  expect_value "$taken" '<=' "$(awk -v c="$cap" 'BEGIN { print c + 1 }')"
  if awk -v a="$alone" -v c="$cap" 'BEGIN { exit !(a > c) }'; then
    expect_value "$taken" '>=' "$(awk -v c="$cap" 'BEGIN { print c - 5 }')"
  fi
}

# enemies COUNT VAR: COUNT enemies 6 m ahead of our V, 2 m apart, neutral with
# a knife (they stand until they are struck); VAR: "ID X Y Z" of the middle one.
enemy=Character.rcr_sixthstreet_hooligan_melee1_knife_wa
enemies() {
  local _spots='' _
  cmd npc spawn clear
  cmd npc spawn "$1" "$enemy"
  expect "npc spawn: $1 gangers ahead" 5
  for _ in $(seq 1 20); do
    npc_spots _spots ours "$x $(awk -v y="$y" 'BEGIN { print y + 6 }') $z" 3.5 "$enemy"
    [ "$(grep -c . <<<"$_spots")" -lt "$1" ] || break
    sleep 0.5
  done
  printf -v "$2" '%s' "$(sort -k3,3n <<<"$_spots" | head -1 | cut -d' ' -f1,4-6)"
}
# beside "ID X Y Z" DX DY: the partner so far from that enemy, facing our V.
beside() { pat "$(awk -v dx="$2" -v dy="$3" '{ print $2 + dx, $3 + dy, $4, 180 }' <<<"$1")"; }
# look_at "ID X Y Z": the pilot's line that keeps our view on that enemy's chest.
look_at() { awk '{ print "act look", $2, $3, $4 + 1.2, 4 }' <<<"$1"; }

# ---- 3. chain lightning at the enemy beside the partner ----
chain() {
  local buff=BaseStatusEffect.Tech_Right_Milestone_3_Buff gun=Items.Preset_Lexington_Default middle='' got='' before after others
  at test-field
  enemies 3 middle
  if [ -z "$middle" ]; then
    miss 'chain lightning: nothing to judge, no enemies came'
    return 0
  fi
  # Between the middle one and its neighbour: in the arc's way too.
  beside "$middle" 1 0
  cmd test give "$gun"
  expect "test give: $gun given" 10
  # The perk's own effector (Technical Ability), and the buff it asks for.
  cmd test effector NewPerks.Tech_Master_Perk_5_inline11
  expect 'test effector: NewPerks.Tech_Master_Perk_5_inline11 put on our V' 5
  pcmd god heal
  pause 2 # settle: the partner's body at its spot on our screen, the gun drawn
  pquery before health
  mark
  pmark
  # (The buff lasts 2 s: anew before each pull.)
  play chain shoot-ahead "$(look_at "$middle")" "cmd presence status apply $buff"
  got=$(await 'partner fire: chain lightning goes on to [1-9][0-9]* enemy' 5 || true)
  shotpair pair-friendly-fire-rest-chain
  pquery after health low
  cmd presence status remove "$buff"
  others=$(psince | grep -acE 'npcs: hit by npc|combat: npc hit applied' || true)
  if [ -z "$got" ]; then
    miss "chain lightning: nothing to judge, no arc went on from the enemy struck ($(since | grep -acF 'partner fire: chain lightning goes on to 0' || true) looked and found none)"
  else
    happened 1 "chain lightning went on to another enemy (${got##*partner fire: }), the partner 1 m from the one struck"
    reject "$sent"
    reject_partner "$landed"
    note "chain lightning: the partner's health $before -> $after %, $others hit(s) of an enemy's on them"
    [ "$others" != 0 ] || expect_changed "$before" "$after" same
  fi
  cmd npc spawn clear
}

# ---- 4. a Mantis Blades leap at the enemy beside the partner ----
leap() {
  local mark_at='' id='' got='' before after blow='MantisBladesAttacks.GrandFinaleAttackTargetDamage'
  cmd test arms Items.MantisBlades
  expect 'test arms: Items.MantisBlades \(Cyb_MantisBlades\) installed and drawn' 10
  cmd test stat CanUseNewMeleewareAttackSpyTree
  expect 'test stat: CanUseNewMeleewareAttackSpyTree is [1-9]' 5
  cmd test stat CanMeleeLeap
  expect 'test stat: CanMeleeLeap is [1-9]' 5
  for _ in 1 2 3; do
    at test-field
    enemies 1 mark_at
    [ -n "$mark_at" ] || continue
    id=${mark_at%% *}
    # Beside it and a little nearer to our V: the nearest the crosshair there.
    beside "$mark_at" 0.9 -0.3
    pcmd god heal
    pause 2 # settle: the partner's body at its spot on our screen
    query before npc "$id" health
    mark
    pmark
    play leap leap-ahead "$(look_at "$mark_at")"
    got=$(await "partner fire: the Relic's blow" 3 || true)
    [ -z "$got" ] || break
  done
  pause 2 # settle: time-based: the game lands the blow a moment after it chose whom (grandFinaleAttackDelay)
  shotpair pair-friendly-fire-rest-leap
  if [ -z "$got" ]; then
    miss 'Mantis Blades: nothing to judge, no leap of three ended in the blow'
    return 0
  fi
  got=${got##*partner fire: }
  if [[ $got == *'looked at'* ]]; then
    miss "Mantis Blades: nothing to judge, our V looked at the partner itself as the blow came: $got"
    return 0
  fi
  happened 1 "leap at npc $id, the partner 0.9 m beside it: $got"
  expect "partner fire: the Relic's blow (at|turned from player [0-9]+ back to) npc $id\b" 1
  # The blades' own sweep may cut a partner that close, as any blow of V's: said, no miss.
  note "the leap: $(since | grep -aE "$sent" | grep -vcF "$blow" || true) cut(s) of the blades' sweep on the partner"
  reject "$sent.*: $blow"
  if ! since | has -E "npcs: $id died"; then
    query after npc "$id" health
    expect_changed "$before" "$after" down
  fi
  cmd npc spawn clear
}

soft grenade frag Items.GrenadeFragRegular
soft grenade incendiary Items.GrenadeIncendiaryRegular
soft burn
soft chain
soft leap
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
