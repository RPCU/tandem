# Shot 10 (8 to 12 s kept, split screen): one boss, the game's boss bar on both HUDs; Nova and Rook both fire at it, moving, and its bar drops on both screens as their hits land; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As boss-sasquatch (passed 2026-12-21) and boss-smasher (2026-12-20):
# the boss spawned by command 15 m ahead of Nova (set up, said in
# shots.txt), shared, its proxy and its bar on Rook's game. What follows
# is played: both pilots fire at it, no "npc punch", no "boss kill", no
# health set. The take ends with it still fighting (or down from their
# fire, as the game decides).
#
# No god mode that shows: "god immortal" on both (hits land, health
# drops, never under 1 %), not "god on" (no damage at all: a V standing
# unhurt under fire). Both Vs strafe between bursts: none stands still.
allow_fallback "hit shown by twitch"
place=${PLACE:-test-field}
record=${BOSS_RECORD:-Character.q113_boss_smasher}
showcase_session
cmd god immortal
pcmd god immortal
at "$place"
# Rook 3 m to Nova's right, both facing where the boss comes.
pat "$(offset "$place" 0.5 3.0)"
cmd test give "${GUN:-Items.Preset_Lexington_Default}"
pcmd test give "${GUN:-Items.Preset_Lexington_Default}"
pause 5 # settle: the first draw's equip animation
mark
pmark
cmd boss spawn "$record"
expect 'bosses: spawning [^ ]+ 15 m ahead at [-0-9.]+ [-0-9.]+ [-0-9.]+ \(true\)' 10
expect 'bosses: our boss [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) shared' 15
expect_partner 'bosses: proxy [0-9]+ [^ ]+ \([a-z]+, type [0-9]+, [0-9]+ weak spots\) here' 20
# Its bar on both HUDs before the recording (a boss the game gives none
# to is no use here: the shot is the bar on both halves).
expect 'bosses: boss bar for our boss [0-9]+ [^ ]+ asked on our HUD' 30
expect_partner 'bosses: boss bar for proxy [0-9]+ [^ ]+ asked on our HUD' 30
await_value bar = shown 12 boss bar
await_pvalue pbar = shown 10 boss bar
query start boss health
note "the boss at $start % before the take"
# Fire in bursts, a step aside between them (left, then right): each V
# moves under the boss's attacks as a player does.
nova_fire=$(
  pilot_file nova-boss <<P
limit 60
act target hostile 40 $record
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 6
  repeat 4
    if tdead == 0
      optional act look target 1
      optional face target tolerance 4 timeout 2
      trigger rt 1 0.25
      wait 0.3
    end
  end
  stick left -1 0 0.8
  repeat 4
    if tdead == 0
      optional act look target 1
      optional face target tolerance 4 timeout 2
      trigger rt 1 0.25
      wait 0.3
    end
  end
  stick left 1 0 0.8
end
P
)
rook_fire=$(
  pilot_file rook-boss <<P
limit 60
act target proxy
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 6
  stick left 1 0 0.7
  repeat 4
    if tdead == 0
      optional act target proxy
      optional act look target 1
      optional face target tolerance 4 timeout 2
      trigger rt 1 0.25
      wait 0.35
    end
  end
  stick left -1 0 0.7
end
P
)
rec_start ours partner
pause 1 # lead-in: the boss coming, its bar on both HUDs
pilot_bg partner "$rook_fire"
rook=$!
pilot_bg ours "$nova_fire"
nova=$!
wait "$nova" || true
wait "$rook" || true
pause 2
rec_stop
query end boss health
note "the boss from $start % to $end % in the take (both players' hits)"
# Both players' hits, each from its own game: the editor's check that the
# bar dropped for both (a take where one side's shots never land is not
# used).
since | grep -cE 'combat: .*hit' | xargs -I{} note "hit lines on Nova's game: {}"
psince | grep -cE 'combat: .*hit' | xargs -I{} note "hit lines on Rook's game: {}"
# Off camera: the boss ended so the next shot's reset finds no boss.
cmd boss kill
expect 'bosses: our boss [0-9]+ [^ ]+ died here' 10
cmd god off
pcmd god off
