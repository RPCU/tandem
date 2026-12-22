# Two games, a blade against bullets: the guest's V, a katana and the blade bullet perks in hand, blocks the host's gangers' shots on its own game (stamina, not health), deflects them back into their copies (the strike reaches the host's real NPC, which recoils there), its slow motion its own; blocks and parries a knife; then the host does the same against the guest's own gangers
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# combat-coverage.md rows 90 and 91, coop-perks.md. The shots are the
# target's game's (Shots.reds), so the game's own
# ProcessBulletBlockAndDeflect runs there, perks and stamina its own. To
# look at: pair-blade-guns (the partner blocking, its gangers on our screen).
# Not asserted unattended: a parry needs the tap timed to the swing the
# guest sees (combat::MeleeHoldUs). The knife's blows meet a held block
# (block-hold): block-tap's 0.25 s taps never reached the block state and
# met a blow in a parry's window once in five sweeps (blocking 0, parrying 0
# at all 6 blows, 2026-12-22); a block or parry is asserted, each counted.
# Deflected bullets go along the
# crosshair (no bullet time): the pilot's view is on the nearest hostile.
allow_fallback "hit shown by twitch"
katana=Items.Preset_Katana_Default
# Each blocking V immortal (it takes its hits, never down): the gangers fire
# before the block starts, and two of them killed the partner's V in it
# (12 % a hit; 2026-12-05), its block, its stamina spent and its deflects
# ended there.
arm() {
  local run=$1
  $run god heal
  $run god immortal
  $run test give "$katana"
  $run test perk Reflexes_Right_Milestone_2 2
  $run test perk Reflexes_Right_Perk_2_1
  $run test perk Reflexes_Right_Perk_2_3
  $run test stamina full
}
# A hold whose blade had to be drawn again says so (block-hold: vanilla
# puts a blade left idle out of combat away, research §13.443): the
# redraw is never silent.
redrawn() {
  if grep -q "the blade drawn again before the hold" "$1"; then
    note "$2: no weapon in hand before the hold: the blade drawn again"
  fi
}
ensure host
partner_join
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pmark
arm pcmd
expect_partner "test give: $katana given" 10
expect_partner 'test perk: Reflexes_Right_Milestone_2 at level [2-9]' 10
expect_partner 'test perk: Reflexes_Right_Perk_2_1 at level [1-9]' 10
await_preport 13 'test blade: weapon Items.Preset_Katana_Default \(blade true\), milestone 2 level [2-9], deflect [1-9]' test blade report
# ---- (a), (b), (c): gunfire on the partner's blocking blade ----
mark
pmark
cmd npc threats spawn puppets side
expect "npc hostile: combat target player [0-9]+'s puppet" 20
expect_partner 'shots: npc [0-9]+.s shot at us fired from its proxy' 20
pquery health_before health points
pquery stamina_before stamina
mkdir -p "$out"
pgame pilot run tools/pilot/routines/block-hold.pilot >"$out/pilot-partner-block.log" 2>&1 &
blocking=$!
pause 4 # settle: the screenshots show the partner blocking (its pilot holds the block meanwhile)
shotpair pair-blade-guns
# (c) Our time runs on while the partner blocks (and slows its own, if it
# does: a deflect's bullet time is its game's alone, time.md).
query dilation dilation
expect_value "$dilation" = no
pquery partnerdilation dilation
wait "$blocking" || note "partner pilot: $(tail -2 "$out/pilot-partner-block.log" | tr '\n' ' ')"
redrawn "$out/pilot-partner-block.log" "partner's gunfire hold"
pquery health_after health points
pquery stamina_after stamina
# (a) Blocked on its game: shots stopped by the blade, stamina spent. Its
# health is noted, not asserted: the second ganger stands 4 m from the
# first, about 50 degrees off the blade's facing (the pilot faces the
# nearest), and its shots hit our V through the block (2026-12-05: npc 10's
# hit, npc 11's parried); which shots a held block lets through is open.
expect_partner "shots: npc [0-9]+'s shot at us (blocked|deflected|parried) by our V" 5
# Stamina spent: its lowest while blocking, the pool's value each block line
# reads, or the value after. Read after the hold alone, it can be full again:
# exhausted, the block drops and the pool refills in about 5 s (vanilla;
# 2026-12-06: 1.2 % at the last block 7 s into the hold, 100 after it).
stamina_low=$stamina_after
for s in $(psince | grep -oE "shot at us (blocked|deflected|parried) by our V \(stamina [0-9.]+" | grep -oE "[0-9.]+$"); do
  if awk -v a="$s" -v b="$stamina_low" 'BEGIN { exit !(a + 0 < b + 0) }'; then stamina_low=$s; fi
done
note "partner's stamina $stamina_before -> $stamina_after after the hold, $stamina_low at its lowest"
expect_changed "$stamina_before" "$stamina_low" down
note "partner's health $health_before -> $health_after while blocking: $(psince | grep -cE "shots: npc [0-9]+'s shot hit our V") shot(s) hit, $(psince | grep -cE "shots: npc [0-9]+'s shot at us (blocked|deflected|parried)") blocked, deflected or parried"
# (b) Deflected, back into the shooter's copy: the strike reaches our real
# NPC, which recoils here (the Defended path). Its attack is
# Attacks.Reflexes_Right_Milestone_2_Deflect, or
# Attacks.Reflexes_Right_Milestone_2_ParryDeflect after a parry (final.reds
# 2.50:177891), named in our table (b32 logged <TDBID:B9A3B53E:2A>).
expect_partner "shots: npc [0-9]+'s shot at us (deflected|parried) by our V" 5
expect "outcomes: player [0-9]+ (blocked|parried) [0-9]+'s attack: it gets the recoil" 5
expect "outcomes: npc [0-9]+ took player [0-9]+'s strike \(Attacks\.Reflexes_Right_Milestone_2_(Parry)?Deflect\): [1-9]" 5
cmd npc hostile clear
pcmd revive fresh
pcmd test stamina full
pcmd god heal
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3 # settle: the partner's revive and heal taken, its puppet at its spot on ours, before the knife; no line shows them
# ---- (d) a knife: blocked (or parried) by the block held on the guest's screen ----
mark
pmark
cmd npc threats spawn puppets side Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect "npc hostile: combat target player [0-9]+'s puppet" 20
pgame pilot run tools/pilot/routines/block-hold.pilot >"$out/pilot-partner-knife.log" 2>&1 || true
redrawn "$out/pilot-partner-knife.log" "partner's knife hold"
# What the guest's defence read of each blow (its proxy's facing against our
# V's, block and parry states; research §13.219): said before the verdict.
note "knife blows on the partner: $(psince | grep -cE "melee hit lands on our V") landed; the first: $(psince | grep -m2 -oE "blocking [^,]*, parrying [^,]*, facing [0-9.]+ degrees.*m off" | tr '\n' ';')"
expect "outcomes: player [0-9]+ (blocked|parried) [0-9]+'s attack: it gets the recoil" 10
note "knife: $(since | grep -cE 'outcomes: player [0-9]+ parried') parried, $(since | grep -cE 'outcomes: player [0-9]+ blocked') blocked"
cmd npc hostile clear
pcmd revive fresh
pause 3 # settle: the hooligan cleared and the partner up before the reverse; no line shows the clear
# ---- (e) the reverse: our blade against the partner's own gangers ----
arm cmd
expect "test perk: Reflexes_Right_Milestone_2 at level [2-9]" 10
pat "$(spot test-field | awk '{ print $1 + 80, $2, $3, $4 }')"
pause 3 # settle: the partner alone in its own region 80 m off (regions.md) before it spawns; no line shows it
pmark
pcmd npc hostile puppets
pcmd npc hostile puppets
expect_partner 'npc hostile: .* spawning \(true\)' 10
pause 3 # settle: the partner's gangers its own (spawned, known to the session) before our V comes near; no line shows it
at "$(spot test-field | awk '{ print $1 + 84, $2, $3, $4 }')"
mark
pmark
expect 'shots: npc [0-9]+.s shot at us fired from its proxy' 45
$game pilot run tools/pilot/routines/block-hold.pilot >"$out/pilot-ours-block.log" 2>&1 || note "our pilot: $(tail -2 "$out/pilot-ours-block.log" | tr '\n' ' ')"
redrawn "$out/pilot-ours-block.log" "our hold"
expect "shots: npc [0-9]+'s shot at us (blocked|deflected|parried) by our V" 5
expect_partner "outcomes: player [0-9]+ (blocked|parried) [0-9]+'s attack: it gets the recoil" 10
pcmd npc hostile clear
cmd revive fresh
pcmd revive fresh
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
