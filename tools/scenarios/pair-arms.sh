# Two games, arm cyberware: the partner's mantis blades, gorilla arms and monowire on its puppet (held, holstered and drawn, a screenshot pair each), its real swings and charged attacks on our NPCs landing with that arm, a takedown with the arms out; then a MaxTac mantis-blade trooper of ours against the partner: its hits reach the partner's V timed to the proxy's swing, blocked with the partner's own blades
# shellcheck shell=bash disable=SC2317,SC2154,SC2153 # (SC2153: $RECORD is tools/scenario.sh's)
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# combat-coverage.md, "Arm cyberware" (its U cells). To look at, in
# $out: pair-arms-ARM-holstered and -drawn (our view of the partner's
# puppet beside its own view): the arm's look on the puppet, holstered (the
# arms' appearance) and drawn (the weapon item), against the partner's own
# V. The status effects of the hits (bleeding, a gorilla's elemental mod)
# are counted, not asserted: their chance is the arm's and the perks'.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pat "$(spot test-field | awk '{ print $1 + 4, $2, $3, $4 }')"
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
  mark
  pmark
  pcmd test arms "$record"
  expect_partner "test arms: $record \($type\) installed and drawn" 10
  await_preport 14 "test arms: installed $record, held $record \($type\)" test arms report
  # (d) Our copy of its puppet holds the same arm.
  await_value held '~' "^$record " 10 held puppet
  shotpair "pair-arms-$name-drawn"
  pcmd test arms holster
  await_value holstered '~' '^none ' 13 held puppet
  shotpair "pair-arms-$name-holstered"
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
  note "$name: $(psince | grep -cE "combat: status effect $RECORD on proxy [0-9]+ sent to its owner") status effect(s) sent, $(since | grep -cE "a guest's one-punch slow motion kept off our V") one-punch slow motion(s) kept off our V"
  # The owner's cuts on the partner's copy, and the ragdoll bodies each
  # game's body lost (research combat.md §13.431: the engine picks the joint).
  note "$name: cuts $(since | grep -oE "outcomes: [0-9]+ loses part [0-9]+" | tr '\n' ' ')/ on the copy $(psince | grep -oE "outcomes: proxy [0-9]+'s body cut as its owner's: .*" | tr '\n' ' ')"
}
mkdir -p "$out"
arm_pair mantis Items.MantisBlades Cyb_MantisBlades
arm_pair gorilla Items.StrongArms Cyb_StrongArms
arm_pair monowire Items.NanoWires Cyb_NanoWires
# (e) A takedown with the arms out: asked of us, accepted, our NPC down.
pcmd test arms Items.MantisBlades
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
cmd npc threats spawn puppets side one Character.maxtac_av_mantis_wa
expect 'threats: 1 hostile .*by player [0-9]+.s puppet' 5
expect_partner 'bosses: proxy [0-9]+ Character.maxtac_av_mantis_wa \(maxtac' 10
pgame pilot run tools/pilot/routines/block-guard.pilot >"$out/pilot-partner-block.log" 2>&1 &
blocking=$!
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
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
