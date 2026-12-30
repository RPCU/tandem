# Two games, arm cyberware: the partner's mantis blades, gorilla arms, monowire and launcher on its puppet (the arms it wears holstered, its own arms hidden while drawn: a screenshot pair and an enlarged close-up each), its real swings and charged attacks on our NPCs landing with that arm, a takedown with the arms out; then a MaxTac mantis-blade trooper of ours against the partner: its hits reach the partner's V timed to the proxy's swing, blocked with the partner's own blades
# shellcheck shell=bash disable=SC2317,SC2154,SC2153 # (SC2153: $RECORD is tools/scenario.sh's)
# partner save: rich
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# combat-coverage.md, "Arm cyberware" (its U cells). To look at, in
# $out: pair-arms-ARM-holstered and -drawn (our view of the partner's
# puppet beside its own view), and pair-arms-ARM-holstered-close and
# -drawn-close (our view's middle, twice as large; the partner 2.5 m in
# front of our V, facing it): the arms on the puppet, holstered (the
# cyberware's arms, players.md "Arm cyberware") and drawn (the weapon item's
# arms, the puppet's own hidden: two hands, never four), against the
# partner's own V. A jacket over the drawn arms is what photo mode shows
# too. The status effects of the hits (bleeding, a gorilla's elemental mod)
# are counted, not asserted: their chance is the arm's and the perks'.
allow_fallback "hit shown by twitch"
ensure host
partner_join
query here position
read -r hx hy hz hyaw <<<"$here"
# The partner 2.5 m in front of our V, facing it (pair-fpp-pose.sh).
front=$(awk -v x="$hx" -v y="$hy" -v z="$hz" -v w="$hyaw" 'BEGIN { r = w * 3.14159265 / 180
  printf "%.2f %.2f %.2f %.1f\n", x - 2.5 * sin(r), y + 2.5 * cos(r), z, w + 180 }')
# A screenshot pair, and our view's middle enlarged twice (the puppet's arms).
closeup() {
  shotpair "$1"
  magick "$out/$1.png" -gravity center -crop 40%x70%+0+0 +repage -resize 200% "$out/$1-close.png" || note "no close-up of $1"
}
# look_says ours|partner PATTERN SECS: a line of the looks round, waited for;
# one that does not come is kept for the round's end, so that every arm has
# its pictures (the launcher's first line ended the run, 2026-12-24).
missed=()
look_says() {
  local who=$1 pattern=$2 secs=$3 start=$SECONDS
  while ((SECONDS - start < secs)); do
    if { if [ "$who" = ours ]; then since; else psince; fi; } | has -E "$pattern"; then
      echo "  ok ($who): $pattern"
      return 0
    fi
    sleep 0.3
  done
  note "NOT SAID ($who) within $secs s: $pattern"
  missed+=("$arm, $who: $pattern")
  return 1
}
# arms_show WANT SECS: what is there to see of the partner's arms on our
# screen (`test query arms`: its own parts, the drawn item's hands), asked
# until it is WANT; what it stays at is kept for the round's end. A log line
# says what we did: with every one of them said, the sleeves were empty
# (10:27, 2026-12-24).
arms_show() {
  local want=$1 secs=$2 start=$SECONDS on_it=''
  while :; do
    query on_it arms
    if grep -qE -- "$want" <<<"$on_it"; then
      echo "  ok: the partner's arms show: $on_it"
      return 0
    fi
    ((SECONDS - start < secs)) || break
    sleep 0.3 # settle: asked again, no line says a mesh is drawn
  done
  note "NOT SHOWN within $secs s: $want, seen '$on_it'"
  missed+=("$arm, its arms on our screen: '$on_it', not $want")
}
# blades_out: the left mantis blade away from the wrist (`blade A B`, metres, as
# the hands came and now): its meshes are on, folded in the forearm, all the same
# (11:28, 2026-12-24). Folded 0.10 to 0.14, out 0.30; out already as the hands came
# twice, so A says nothing (2026-12-29).
blades_out() {
  local blade start=$SECONDS
  while :; do
    query blade arms
    if awk '{ exit !($NF >= 0.2) }' <<<"$blade"; then
      echo "  ok: the blades are out: $blade"
      return 0
    fi
    ((SECONDS - start < 4)) || break
    sleep 0.3 # settle: asked again, no line says a blade has moved
  done
  note "NOT SHOWN: the blades stay folded, '$blade'"
  missed+=("$arm: its blades stay folded on our screen ('$blade')")
}
# launcher_aimed: the left arm raised ahead, the right one hanging. V's own
# clip leaves the right one straight out to the side (its hand 0.74 m aside,
# 1.5 m up in the rig; seen at 17:34, 2026-12-24).
launcher_aimed() {
  local hands start=$SECONDS
  while :; do
    query hands hands
    if [[ $hands == left*right* && $hands != *\?* ]] && awk '{ exit !($2 > 1.2 && $3 > 0.2 && $6 < 1.1 && $8 < 0.5) }' <<<"$hands"; then
      echo "  ok: the launcher aimed, the other arm down: $hands"
      return 0
    fi
    ((SECONDS - start < 4)) || break
    sleep 0.3 # settle: asked again, no line says an arm has moved
  done
  note "NOT SHOWN: the left arm aiming and the right one down, '$hands'"
  missed+=("$arm: its arms on our screen are at '$hands', not the left ahead and the right down")
}
# undrawn SCREEN WHAT: on that screen, the other V has nothing in its hands while
# this one's V has: its own arms, no part of an item's. (The game's cutscene
# body copied our V's hands: each saw its own blades on the other, 17:33,
# 2026-12-24; then its holstered arms, which took the other's own as they
# went: empty sleeves, 19:36.) WHAT: what this one's V does. Asked for 6 s: a
# body built again takes its look first.
undrawn() {
  local screen=$1 what=$2 seen start=$SECONDS
  while :; do
    case $screen in
    partner) pquery seen arms ;;
    *) query seen arms ;;
    esac
    if grep -qE '^none own [1-9][0-9]* hands 0 other 0 ' <<<"$seen"; then
      echo "  ok ($screen): the other V shows its own arms, nothing drawn, beside $what: $seen"
      return 0
    fi
    ((SECONDS - start < 6)) || break
    sleep 0.3 # settle: asked again, no line says a mesh is drawn
  done
  note "ON THE $screen SCREEN the other V, nothing drawn, shows '$seen' beside $what"
  missed+=("$what drawn, the other V on the $screen's screen: '$seen'")
}
# plain_arms: our V wears no arm cyberware yet: on the partner's screen its
# puppet has no part of any, whatever the partner's V wears or draws.
plain_arms() {
  local parts
  parts=$(psince | grep -E "arms: player [0-9]+'s parts shown:" | tail -1 || true)
  if grep -qE 'mantisblade|launcher|monowire|strongarms' <<<"$parts"; then
    note "ON THE partner SCREEN our plain arms show the partner's: ${parts#*shown:}"
    missed+=("$1, our V's plain arms on the partner's screen: ${parts#*shown:}")
  fi
}
drawn_arms=0
# The partner's arm cyberware ARM (RECORD, item type TYPE; its holstered
# arms group GROUP) on its puppet: drawn, then put away, a close-up each.
arm_look() {
  local arm=$1 record=$2 type=$3 group=$4 holding=''
  pat "$front"
  mark
  pmark
  pcmd test arms "$record"
  look_says partner "test arms: $record \($type\) installed" 10 || true
  # Its look sent with the cyberware's arms; our copy takes them on the same body.
  look_says partner "our look sent: [0-9]+ keys, [0-9]+ clothes, arms $group," 10 || true
  look_says ours "look: entity [0-9a-f]+: its arms alone are others, [0-9]+ keys for [0-9]+, on the same body" 15 || true
  if [ "$arm" = launcher ]; then
    # Drawn only while its button is held: the pilot holds it 12 s, then
    # puts it away unfired (launcher.pilot).
    # Turned 30 degrees off our V: a launcher drawn with a friendly under the
    # crosshair goes to the game's own Safe state (left arm 1), which puts it
    # away 2 s later, a companion in single player too (LeftHandCyberwareSafe,
    # final.reds; put away after 2.2 s three times, 2026-12-26).
    # LAUNCHER_AT_US=1: facing us, to see just that.
    [ -n "${LAUNCHER_AT_US:-}" ] || pat "$(awk '{ print $1, $2, $3, $4 + 30 }' <<<"$front")"
    pause 3 # settle: our copy's new body standing before the launcher comes out; no line says when it is dressed
    pcmd test arms launcher ready
    look_says partner 'test arms: launcher filled \([0-9]+ round\(s\) before\), on the button Items.ProjectileLauncher, 0 choice hub\(s\), zone [0-9]+; in the inventory true .*restricted false' 5 || true
    pause 1 # settle: the rounds filled a tick later; no line says it
    # (On keys: the gadget button is the middle mouse button, the weapon
    # button Alt, r6/config/inputUserMappings.xml; the pilot binds neither.)
    pgame pilot run tools/pilot/routines/launcher.pilot --keys rb=mouse2,y=alt >"$out/pilot-partner-launcher.log" 2>&1 &
    holding=$!
    # The held button alone drew nothing now and then (13:11, 2026-12-24; it
    # pings too): asked for then as the game's own script does, the button
    # down by then. Never once it is out: asked again it is put away (0.9 s
    # after the button drew it, 2026-12-26, twice).
    pawait "pose stream: our V's launcher is out" 4 >/dev/null ||
      pcmd test arms launcher draw
  fi
  # Hidden at once, or (the body not dressed yet then) when looked at again.
  look_says ours "arms: player [0-9]+'s own arms hidden(, $record drawn in its hand| again): [0-9]+ parts" "$([ -n "$holding" ] && echo 8 || echo 30)" || true
  pause 2 # settle: the rebuilt body dressed and the weapon item's meshes streamed in before the picture; no line says when
  # Hands to see, the item's, and none of its own under them; then the
  # occasion: the arm was in its hand.
  arms_show "^$record own 0 hands [1-9]" 4
  [ "$arm" != mantis ] || blades_out
  [ "$arm" != launcher ] || launcher_aimed
  # Charging as its button is held (left arm 5), not Safe (1).
  [ "$arm" != launcher ] || look_says partner "hands: our V holds $record .*, left arm 5;" 2 || true
  query in_hand arms
  # shellcheck disable=SC2154 # (set by query)
  [[ $in_hand != "$record "* ]] || drawn_arms=$((drawn_arms + 1))
  undrawn partner "$record"
  plain_arms "$record drawn"
  closeup "pair-arms-$arm-drawn"
  if [ -n "$holding" ]; then
    wait "$holding" || note "partner pilot (launcher): $(tail -2 "$out/pilot-partner-launcher.log" | tr '\n' ' ')"
  fi
  pcmd test arms holster
  look_says ours "arms: player [0-9]+'s own arms shown again: " 15 || true
  pause 2 # settle: the holster's animation done before the picture; no line says when
  arms_show '^none own [1-9][0-9]* hands 0 other 0 ' 4
  undrawn partner "$record put away"
  plain_arms "$record put away"
  closeup "pair-arms-$arm-holstered"
}
strikes=0
arm_pair() {
  local name=$1 record=$2 type=$3
  # The partner's V up and whole before its next arm: the ganger it fought
  # shoots back, and in a session the pilot's "god on" does not hold (the
  # revive's Immortal override replaces it, Revive.reds Protect): after the
  # mantis round the partner lay down and the gorilla arms, installed, were
  # never drawn (b 8b2b44e0, 2026-12-05).
  cmd npc hostile clear
  pmark
  pcmd revive fresh
  pcmd god heal
  expect_partner 'revive fresh: no recent revive' 5
  if psince | has 'revive fresh: our V was down: it stands up'; then
    expect_partner 'revive: our V is up, nothing of being down left' 20
    pause 2 # settle: the state machine past its death state (Revive.reds CheckUp's 2 s) before the arm is drawn; no line shows it
  fi
  pat "$(spot test-field | awk '{ print $1 + 4, $2, $3, $4 }')"
  mark
  pmark
  pcmd test arms "$record"
  expect_partner "test arms: $record \($type\) installed and drawn" 10
  await_preport 14 "test arms: installed $record, held $record \($type\)" test arms report
  # (d) Our copy of its puppet holds the same arm.
  await_value held '~' "^$record " 10 held puppet
  pcmd test arms holster
  await_value holstered '~' '^none ' 13 held puppet
  pmark
  pcmd test arms "$record"
  expect_partner "test arms: $record \($type\) installed and drawn" 14
  # (a) Its swings on our ganger: each a strike from its puppet, with the
  # arm. Its attack is a record, by name or id ($RECORD): the pilot's
  # charged swing is MantisBladesAttacks.MantisBladesStrongAttack1 (logged
  # <TDBID:E760339E:2D> until our table had it, 2026-12-05), the gorilla
  # arms' light swing an Attacks record not yet named (0x1932cc33fc,
  # combat.md §13.201).
  cmd npc spawn 1
  pause 3 # settle: the ganger spawned here and its proxy on the partner's game before it swings; no line shows the proxy
  pgame pilot run tools/pilot/routines/arms.pilot >"$out/pilot-partner-$name.log" 2>&1 || note "partner pilot ($name): $(tail -2 "$out/pilot-partner-$name.log" | tr '\n' ' ')"
  expect "outcomes: npc [0-9]+ took player [0-9]+'s strike \($RECORD\): [0-9.]+ health, with $record \($type\)" 10
  expect_partner "outcomes: strike on proxy [0-9]+: [0-9.]+ health, [0-9.]+ poise, flags [0-9]+, zone [0-9]+, part -?[0-9]+, attack $RECORD" 5
  # Down by the partner: a kill, or a knock-out when its last blow is
  # non-lethal (a gorilla arm's, a bleed tick's: NPCPuppet.OnPotentialDeath).
  expect 'npcs: [0-9]+ (died \(killer: player ([2-9]|[1-9][0-9]+)\)|knocked out \(by player ([2-9]|[1-9][0-9]+)\))' 30
  strikes=$((strikes + $(psince | grep -cE "outcomes: strike on proxy [0-9]+: .* attack $RECORD" || true)))
  note "$name: $(psince | grep -cE "combat: status effect $RECORD on proxy [0-9]+ sent to its owner") status effect(s) sent, $(since | grep -cE "a guest's one-punch slow motion kept off our V") one-punch slow motion(s) kept off our V"
  # The owner's cuts on the partner's copy, and the ragdoll bodies each
  # game's body lost (research combat.md §13.431: the engine picks the joint).
  note "$name: cuts $(since | grep -oE "outcomes: [0-9]+ loses part [0-9]+" | tr '\n' ' ')/ on the copy $(psince | grep -oE "outcomes: proxy [0-9]+'s body cut as its owner's: .*" | tr '\n' ' ')"
}
mkdir -p "$out"
# Every arm's look first, before any fight, the launcher last (its look
# only: drawn in the left hand while its button is held).
arm_look mantis Items.MantisBlades Cyb_MantisBlades holstered_mantis
arm_look gorilla Items.StrongArms Cyb_StrongArms holstered_strong
arm_look monowire Items.NanoWires Cyb_NanoWires holstered_nanowire
# (Both immortal for it: let go wrongly it fires, at our V 2.5 m in front.)
cmd god on
pcmd god on
arm_look launcher Items.ProjectileLauncher Cyb_Launcher holstered_launcher
cmd god off
pcmd god off
# The other way round: our V's blades, then its gun, on the partner's screen
# alone.
arm=ours
pcmd test arms holster
cmd test arms Items.MantisBlades
await_pvalue theirs '~' '^Items.MantisBlades ' 15 held puppet
undrawn ours Items.MantisBlades
# Both drawn, each its own; the partner's body built again for its new arms
# while our V's blades are out, then its arms put away beside them.
pcmd test arms Items.StrongArms
await_value theirs '~' '^Items.StrongArms ' 20 held puppet
arms_show '^Items.StrongArms own 0 hands [1-9]' 10
await_pvalue theirs '~' '^Items.MantisBlades own 0 hands [1-9]' 10 arms
pcmd test arms holster
await_value theirs '~' '^none ' 15 held puppet
undrawn ours "Items.MantisBlades, the partner's put away"
cmd test arms holster
await_pvalue theirs '~' '^none ' 15 held puppet
cmd test give Items.Preset_Lexington_Default
await_pvalue theirs '~' '^Items.Preset_Lexington_Default ' 15 held puppet
undrawn ours Items.Preset_Lexington_Default
cmd test arms holster
await_pvalue theirs '~' '^none ' 15 held puppet
happened "$drawn_arms" 'arm cyberware drawn in the hand of the partner on our screen'
if [ ${#missed[@]} -gt 0 ]; then
  fail "the arms' looks: ${#missed[@]} line(s) never said or arms not shown ($(printf '%s; ' "${missed[@]}")); the pictures are in $out"
fi
arm_pair mantis Items.MantisBlades Cyb_MantisBlades
arm_pair gorilla Items.StrongArms Cyb_StrongArms
arm_pair monowire Items.NanoWires Cyb_NanoWires
# (e) A takedown with the arms out: asked of us, accepted, our NPC down.
# The blades' arms in its look again: our copy takes them first.
mark
pcmd test arms Items.MantisBlades
expect "look: entity [0-9a-f]+: its arms alone are others, [0-9]+ keys for [0-9]+, on the same body" 15
expect "arms: player [0-9]+'s own arms hidden, Items.MantisBlades drawn in its hand: " 30
cmd npc spawn 1
pause 4 # settle: the ganger spawned here and its proxy on the partner's game before the grab; no line shows the proxy
mark
pmark
pcmd takedown grab
expect_partner 'takedowns: host (accepted|refused) our grab on [0-9]+' 10
pcmd takedown kill
expect_partner 'takedowns: host accepted our takedown on [0-9]+' 10
# (c) A MaxTac trooper's mantis blades against the partner: its hit is ours
# to compute, the partner's game runs it on its V when its proxy's swing
# lands there, and the partner's blades block it. The partner's V immortal
# and its block held from the first swing on: the trooper strikes within
# 3 s of its spawn, four blows of 27 % a second apart, and a block begun
# after them found the V down, nothing more landing (2026-12-06: each blow
# landed unblocked, our V 98 degrees off the proxy's facing, before the
# pilot ran).
cmd npc hostile clear
# The "npc spawn" gangers gone too: one of the rounds above, up and armed,
# shot the partner through the trooper's round (npc 190, a Tyger Claw,
# 8f153088 2026-12-06).
cmd npc spawn clear
expect 'npc spawn clear: [0-9]+ test body\(ies\) deleted' 5
pcmd revive fresh
pcmd test stamina full
pcmd god heal
pcmd god immortal
pcmd test arms Items.MantisBlades
expect_partner 'test arms: Items.MantisBlades \(Cyb_MantisBlades\) installed and drawn' 13
# The partner back on its spot: the trooper spawns 4 m to the side of its
# puppet, so where they stand depends on where it is. Three rounds of swings
# and a takedown had walked it 30 m off, to (-928.8 1904.8). One trooper
# spawned behind metal (each shot stopped at its muzzle on
# metal_hollow.physmat) and the other lost sight of the puppet 4.5 m away
# ("line of sight failed true"). No blow landed in 45 s (a 2026-12-21).
pat "$(spot test-field | awk '{ print $1 + 4, $2, $3, $4 }')"
mark
pmark
# One trooper: two took turns, and the block, its view on the one that
# struck last, met the other's blow 120 degrees off (no defence under 135,
# 2026-12-21). Guarded as soon as its proxy is on the partner's game: it
# struck 6 s after its spawn, before "npc hostile" (said every 5 s) named
# its target, and a block begun after that line met its first blow
# unguarded (blocking 0) and no other in its 12 s (round 24, 2026-12-21).
# Its pilot first, waiting for an enemy: started after the spawn, it blocked
# after the only blow (2026-12-25).
pgame pilot run tools/pilot/routines/block-guard.pilot >"$out/pilot-partner-block.log" 2>&1 &
blocking=$!
for _ in $(seq 1 80); do
  grep -q 'READY' "$out/pilot-partner-block.log" && break
  kill -0 "$blocking" 2>/dev/null || break
  sleep 0.25
done
cmd npc threats spawn puppets side one Character.maxtac_av_mantis_wa
expect 'threats: 1 hostile .*by player [0-9]+.s puppet' 5
expect_partner 'bosses: proxy [0-9]+ Character.maxtac_av_mantis_wa \(maxtac' 10
expect "npc hostile: combat target player [0-9]+'s puppet" 30
expect_partner "npcs: hit by npc [0-9]+: [0-9.]+ physical, .*, type (7|12), attack $RECORD" 45
expect_partner "npcs: npc [0-9]+'s melee hit on our V held [0-9.]+ ms" 5
pause 4 # settle: the screenshot shows the partner blocking (its pilot holds the block meanwhile)
pshot pair-arms-maxtac-partner
wait "$blocking" || note "partner pilot (block): $(tail -2 "$out/pilot-partner-block.log" | tr '\n' ' ')"
# What the partner's defence read of each blow (its proxy's facing against
# its V's, block and parry states; research §13.219): said before the verdict.
note "maxtac blows on the partner: $(psince | grep -cE "melee hit lands on our V") landed, $(psince | grep -cE "melee hit lands on our V: (blocking 1|blocking [0-9.]+, parrying 1)") blocking or parrying; the last: $(psince | grep -oE "blocking [^,]*, parrying [^,]*, facing [0-9.]+ degrees.*m off" | tail -1)"
expect "outcomes: player [0-9]+ (blocked|parried) [0-9]+'s attack: it gets the recoil" 10
cmd npc hostile clear
pcmd revive fresh
pcmd god heal
pcmd god off
pcmd test arms holster
happened "$strikes" 'strikes of the arms on the partner'"'"'s copies of our NPCs'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
