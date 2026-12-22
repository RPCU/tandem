# As a guest: the host's NPC dies beside us and its body lies here; the host walks off past the link: the body goes from our game with the host's NPCs, and none lies there afterwards
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Not run in game (written 2026-12-13 with the core fix: sim-fuzz's "guest
# shows a body its owner let go"). What it settles: that our game takes a
# body's "gone" at a parting as it takes its owner's (the corpse despawned,
# no proxy left dead in `npc list`), and that nothing of it stays when the
# link breaks before its owner clears it.
ensure join
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
mark
# The mock host starts 400 m off with two NPCs and walks up to 8 m from
# us at once (20 m/s: there in 20 s, linked within 150 m), kills the first
# at 30 s and walks off at 45 s, back to 400 m (past the link's 190 m in
# about 9 s: its living NPC is handed to us, its body is its own still).
# Walking off goes back to --region-far: from 20 m with no walk up (as
# written first) it never moved, and the link held (2026-12-21).
# Round our V's spot (--region-at), placed before we join: anchored on our
# V instead, it stood nowhere until it heard us, and a session where
# nobody is placed links a joiner on a guess (regions.md, "A late
# joiner"): linked with it, then with nobody 0.19 s later, two lines that
# answered this scenario's link expects at its join (2026-12-21).
peer host --mode region --region-at "$x,$y,$z" --region-far 400 --region-walk-at 0 --region-npcs 2 \
  --region-kill-at 30 --region-leave-at 45 --region-speed 20 --body male
expect 'in the session as player' 30
expect_peer 'region: linked with player 2' 40
expect 'regions: linked with player 1' 10
expect 'puppet [0-9]+: controller handed to the engine' 30
# 30 s from the mock's start, which the window above does not begin with.
expect_peer 'region: our npc [0-9]+ died \(killer: player 1\) \(--region-kill-at\)' 45
cmd npc list
expect 'npc list: [0-9]+ proxy .* dead' 10
shot regions-corpse-part-body
# The host walks off: apart, and the body went with it.
expect_peer 'region: walking off, leaving our NPCs where they are' 40
mark
expect 'regions: linked with nobody' 60
mark
cmd npc list
expect 'npc list: our V at' 10
synced
reject 'npc list: [0-9]+ proxy .* dead'
shot regions-corpse-part-gone
reject 'watchdog: game thread silent'
