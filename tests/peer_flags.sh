#!/usr/bin/env bash
# Every option tandem-peer's usage lists must parse (a listed but unparsed
# --record cost an in-game test run). Usage: peer_flags.sh PATH/tandem-peer
set -euo pipefail
peer=$1
declare -A value=(
  ["--port"]=27451 ["--look"]=random ["--look-keys"]=looks ["--seed"]=7 ["--arms-change"]=5 ["--shape"]="eyes=5" ["--shape-then"]="nose=3" ["--shape-at"]=9 ["--dress"]=5 ["--name"]=test ["--body"]=male ["--voice"]=female ["--mode"]=idle ["--offset"]="1,2,3"
  ["--port"]=27451 ["--look"]=random ["--look-keys"]=looks ["--seed"]=7 ["--look-change"]=5 ["--shape"]="eyes=5" ["--shape-then"]="nose=3" ["--shape-at"]=9 ["--dress"]=5 ["--name"]=test ["--body"]=male ["--voice"]=female ["--mode"]=idle ["--offset"]="1,2,3"
  ["--delay"]=100 ["--rate"]=30 ["--pose"]=x.tpose ["--vehicle"]=Vehicle.x
  ["--drive-seconds"]=5 ["--park-walk"]=3 ["--drive-radius"]=60 ["--drive-speed"]=0 ["--seat-from"]=40 ["--seat-load"]=8 ["--freeze"]=1.5 ["--radio"]=radio_station_09_downtempo ["--paint"]="ff0000,00ff00@120" ["--paint-off-at"]=20 ["--summon"]=5 ["--summon-again"]=15 ["--summon-board"]=10 ["--summon-other"]=5 ["--other-vehicle"]=Vehicle.y ["--time"]=06:30 ["--weather"]=24h_weather_rain
  ["--record"]=x.rec ["--replay"]=x.rec ["--anims"]=x.anims ["--hit-npcs"]=2 ["--hit-you"]=2 ["--pause-at"]=10 ["--pause-for"]=3
  ["--drive-seconds"]=5 ["--time"]=06:30 ["--weather"]=24h_weather_rain ["--rain-wetness"]="0.9,0.8"
  ["--record"]=x.rec ["--replay"]=x.rec ["--hit-npcs"]=2 ["--pause-at"]=10 ["--pause-for"]=3
  ["--grab-npcs"]=5 ["--carry-npcs"]=5 ["--hold-npcs"]=5
  ["--relay"]=relay.example.org:27460 ["--code"]=k7q-2m9
  ["--relay-token"]=00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff
  ["--host-key"]=00112233445566778899aabbccddeeff ["--host-invite"]=--check ["--public"]=--check
  ["--hack-npcs"]=4 ["--hack-action"]=QuickHack.BlindHack ["--hack-effect"]=BaseStatusEffect.Blind
  ["--hack-player"]=6 ["--npc-hack"]=AIQuickHack.HackRevealPosition ["--hack-car"]=5
  ["--npc"]=Character.x ["--detect-at"]=15 ["--detect-for"]=10 ["--camo"]=10 ["--camo-record"]=BaseStatusEffect.OpticalCamoCoolPerkShort ["--shoot"]=3
  ["--strike"]=nonlethal ["--difficulty"]=veryhard ["--area-hit"]=5
  ["--friendly-fire"]=on ["--enemy-scaling"]=on ["--enemy-damage"]=2 ["--enemy-scaling-health"]=0.8 ["--near-npc"]=--check ["--throw"]=5 ["--throw-item"]=Items.x ["--smart"]=5 ["--defend"]=5
  ["--hit-you-melee"]=on ["--hit-you-kind"]=explosion ["--hit-record"]=Character.x
  ["--throw-kind"]=knife ["--arms"]=mantis ["--arms-style"]=brand ["--arms-colours"]='00FF00,FF00FF' ["--skin"]=05_bl_espresso ["--barefoot"]=20 ["--strike-attack"]=Attacks.x ["--strike-you"]=4
  ["--drive-through"]=--check ["--protocol"]=26 ["--hello-layout"]=old
  ["--region-placed"]=a0b1c2d3e4f5 ["--region-kill-at"]=10 ["--region-npc-strike"]=45 ["--region-immortal"]=said ["--hack-interrupt"]=3 ["--reveal-device"]=a0b1c2d3e4f5@6 ["--contest"]=duel
  ["--fracture"]="a0b1c2d3e4f5:glass:1,2,3@4" ["--prop"]="a0b1c2d3e4f5:1,2,3@4" ["--push-prop"]="a0b1c2d3e4f5:1,2,3@4" ["--turret-seen"]=a0b1c2d3e4f5@3 ["--turret-shots"]=2 ["--turret-hands"]="a0b1c2d3e4f5:1,2,3@4" ["--turret-hands-for"]=20
  ["--footsteps"]=--check ["--throw-bounce"]=--check ["--throw-by-npc"]=--check ["--abilities"]=4
  ["--charge"]=6 ["--hack-traffic"]=5 ["--hover"]=1 ["--link-answer-after"]=3 ["--link-outcome"]=decline
  ["--no-fast-travel"]=--check ["--ricochet"]=--check ["--shot-smart"]=--check ["--vendor-crowd"]=--check
  ["--story"]=x.story ["--answer"]=1 ["--reply"]=12345 ["--suggest"]=0 ["--ahead"]=4 ["--show-step"]=5 ["--echo-pose"]=--check
  ["--restrict"]=GameplayRestriction.NoCombat ["--restrict-at"]=2 ["--restrict-for"]=5 ["--prefabs"]="7a3d0c5e9b1f2468,10" ["--activities"]="7a3d0c5e,10" ["--activities-at"]=3 ["--activities-running"]="bee@-1811.4/-2326.7/40.5" ["--activities-then"]="7a3d0c5e,11" ["--activities-then-at"]=20 ["--host-world"]="watson_prolog_lock=0,ep1_side_content=1;3" ["--gates"]=3 ["--status"]=BaseStatusEffect.Burning@4-10
  ["--shoot-you"]=3 ["--shot-weapon"]=Items.x
  ["--sandevistan-at"]=10 ["--sandevistan-for"]=5 ["--sandevistan-scale"]=0.25 ["--scan-at"]=10 ["--call-at"]=10 ["--upload-at"]=10
  ["--metro-at"]=5 ["--metro-for"]=40 ["--seat"]=seat_front_right ["--driver-npc"]=Character.x ["--scene-seconds"]=5
  # A flag without a value: followed by another flag that takes none.
  ["--scene"]=--check ["--ride-along"]=--check ["--play-loop"]=--check ["--stops"]=--check
  ["--play"]=x.tplay ["--play-offset"]="1,2,3" ["--save-play"]=x.tplay ["--record-session"]=x.tsession ["--play-session"]=x.tsession ["--trace"]=x.ttrace
  ["--travel-at"]=15 ["--travel-to"]="-915,1879.5,36.3" ["--travel-point"]=FastTravel.x
  ["--offer-regroup"]=10 ["--regroup-answer"]=no
  ["--ask-skip"]=8 ["--skip-hours"]=2 ["--skip-reason"]=sleep ["--skip-answer"]=no
  ["--activity"]=workspot ["--activity-at"]=4 ["--activity-for"]=10 ["--activity-workspot"]='base\workspots\x.workspot' ["--optics-look"]=1
  ["--activity-paired"]=yes
  ["--latency"]=120 ["--jitter"]=40 ["--loss"]=5 ["--reorder"]=2.5 ["--burst"]=3
  ["--traffic-report"]=--check ["--legacy-wire"]=--check
  ["--drop-item"]=Items.FirstAidWhiffV0 ["--loot-quest"]=Keycards.x ["--take-items"]=2 ["--remove-corpses"]=5
  ["--go-down"]=10 ["--go-out"]=10 ["--revive"]=3
  ["--path"]=x.path ["--save-path"]=x.path
  ["--drop"]=0.2 ["--dup"]=0.2 ["--fault-seed"]=7 ["--vanish-at"]=20
  ["--held-record"]=Items.x:Wea_Handgun:Weapon ["--vehicle-record"]=Vehicle.x:Car:2 ["--look-piece"]=Items.x:Clo_Legs
  ["--npc-record"]=Character.x:Human:Female ["--unknown"]="Items.x,Vehicle.x"
  ["--car-damage"]=5 ["--exit-at"]=8 ["--scene-anim"]=2-6 ["--exit-kind"]=knocked ["--bump"]=3 ["--shoot-cars"]=4
  ["--gunner"]=5 ["--gunner-seat"]=seat_back_left ["--ram-npcs"]=3 ["--chase"]=5
  ["--device"]="1a2b3c4d5e6f7788:DoorControllerPS:open,unlocked@8" ["--device-answer"]=closed ["--device-after"]=2 ["--device-hack"]="1a2b3c4d5e6f7788:TVControllerPS:distract:12@8"
  ["--breach"]="a0b1c2d3e4f50617:AccessPointControllerPS@4" ["--programs"]="NetworkCameraShutdown,0x1234" ["--breach-failed"]=--check
  ["--interact"]="5eed00000000aa01:QuestCustomAction:0x1234@3" ["--interact-answer"]=host-only
  ["--own-gig"]="4242+@3"
  ["--region-far"]=1000 ["--region-npcs"]=3 ["--region-record"]=Character.x ["--region-walk-at"]=10
  ["--region-leave-at"]=20 ["--region-leave-linked"]=3 ["--region-speed"]=25 ["--region-cars"]=2
  ["--region-driver"]=--check ["--region-chase"]=--check ["--region-lamps"]=--check
  ["--region-at"]="1,2,3" ["--region-defeat-at"]=10 ["--region-defeat-by"]=2 ["--region-up-at"]=20 ["--region-knockout"]=--check
  ["--traffic"]=4 ["--traffic-at"]=30 ["--traffic-vehicle"]=Vehicle.x ["--wreck-at"]=10 ["--dent-traffic"]=20 ["--parked-east"]=25 ["--street-through"]=--check ["--ram-traffic"]=3 ["--ram-driven"]=--check ["--steal-at"]=12 ["--steal-driven"]=--check
  ["--heat"]=3 ["--heat-at"]=5 ["--heat-for"]=20 ["--crime-at"]=8
  ["--hurt"]=4 ["--hurt-hit"]=npc ["--melee"]=5 ["--menu-at"]=10 ["--loading-at"]=10 ["--react-npcs"]=3 ["--voice-npcs"]=3 ["--corpse-npcs"]=8 ["--voice-trigger"]=tandem_test ["--voice-line"]=1498223335105585152
  ["--hold"]=Items.x ["--hold-left"]=Items.x ["--holster-at"]=10
  ["--level"]=30 ["--npc-level"]=25 ["--lend"]=owner ["--unlock-vehicle"]=Vehicle.x ["--vendor"]="Character.x@1,2,3#1a2b3c4d5e6f7788" ["--vendor-dies"]=10 ["--trade-offer"]=--check ["--trade-accept"]=--check ["--trade-silent"]=--check ["--trade-settles"]=--check
  ["--trade-give"]=Items.CommonMaterial1:2 ["--trade-money"]=100 ["--trade-asks"]=50 ["--race-join"]=4
  ["--link"]=ask ["--link-at"]=5 ["--unlink-at"]=9 ["--ping"]=4 ["--answer-pings"]=--check ["--tag"]=6 ["--reveal"]=8 ["--waypoint"]="-915,1879.5,36.3" ["--waypoint-kind"]=objective ["--waypoint-clear"]=20 ["--mark-target"]=nearest ["--hack-npc"]=nearest
)
flags=$("$peer" --help 2>&1 | grep -oE '^  --[a-z-]+' | tr -d ' ' | sort -u) || true
[ -n "$flags" ] || {
  echo "no options in the usage text" >&2
  exit 1
}
status=0
for flag in $flags; do
  if [ -z "${value[$flag]:-}" ]; then
    echo "$flag: listed in the usage, no test value here (add one)" >&2
    status=1
  elif ! "$peer" host --check "$flag" "${value[$flag]}" >/dev/null 2>&1; then
    echo "$flag: listed in the usage, rejected by the parser" >&2
    status=1
  # A flag takes nothing: the option after it is its own (--echo-pose took the
  # next one as its value, and --body with it, unseen).
  elif [ "${value[$flag]}" = --check ] && ! "$peer" host --check "$flag" --name test >/dev/null 2>&1; then
    echo "$flag: takes no value in the usage, and the parser takes the option after it" >&2
    status=1
  fi
done
exit $status
