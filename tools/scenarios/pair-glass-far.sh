# Two games: a pane the partner breaks 150 m from our V breaks on our screen at once, while our V stays away (its entity in our world), not when our V comes within 120 m
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Where: GLASS_AT (as pair-glass; unset: found in game, find_glass). Our
# V then stands at a fixture 100 to 250 m from it, the partner beside it.
# Verdict: the partner's game breaks the entity found, our game triggers
# its part while our V is far (the entity streamed in) and shows it
# fractured within seconds; never "which waited for us". Our game may not
# keep that entity in its world at 150 m: then it says so and the break
# waits, and our V coming back beside it must show it, which waited
# (devices.md, "Glass and breakable scenery").
# To look at (the screenshot, our V turned toward it): the pane broken
# across the street.
ensure host
find_glass
partner_join
# The partner 2 m south of the glass found (as pair-glass).
read -r gx gy gz <<<"$glass_spot"
py=$(awk -v y="$gy" 'BEGIN { print y - 2.0 }')
pat "$gx $py $gz 0"
# Our V far from it, looking at it, at a fixture 100 to 250 m off: each has
# ground. (A spot reckoned at the glass's own height had none on any side of
# the test field's glass: our V fell for a minute at each, 2026-12-22 and 27.)
stood=''
for name in $(fixtures); do
  read -r fx fy fz _ <<<"$(spot "$name")"
  read -r way yaw <<<"$(awk -v x="$fx" -v y="$fy" -v a="$gx" -v b="$gy" 'BEGIN { dx = a - x; dy = b - y; d = sqrt(dx * dx + dy * dy); if (d < 1) d = 1; printf "%.0f %.1f", d, atan2(-dx, dy) * 45 / atan2(1, 1) }')"
  ((way >= 100 && way <= 250)) || continue
  if at "$fx $fy $fz $yaw" try; then
    stood=1 far=$way
    note "our V at $name, $way m from the glass"
    break
  fi
done
[ -n "$stood" ] || fail "our V could not stand at a fixture 100 to 250 m from the glass"
pause 4 # settle: our world streamed round our V's new place
mark
pmark
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [0-9]+ replayed' 5
# The first found whole on the partner's game too (a part an earlier run
# broke stays broken there while the street is loaded, 2026-11-28), broken
# by the partner: its part's trigger, else an impulse at it, as a blast
# would. Its hook must tell the break, naming the entity (6 s at most).
told='' tries=0
for hex in "${glass_found[@]}"; do
  ((tries < 4)) || break
  pmark
  pcmd glass at "$hex"
  line=$(pawait "glass: $hex " 5) || line="glass: $hex no answer"
  if ! [[ $line =~ :\ [1-9][0-9]*\ part\(s\),\ 0\ fractured ]]; then
    note "partner: ${line#*glass: }: not whole there"
    continue
  fi
  tries=$((tries + 1))
  pmark
  pcmd glass part "$hex"
  expect_partner "glass: part [^ ]+ of $hex \\(fractured false\\): triggered" 5
  if pawait "glass: part [^ ]+ of $hex broke here at \\(.*\\): told" 6 >/dev/null; then
    told=$hex
    break
  fi
  note "partner: $hex's part triggered, no break told: an impulse at it"
  pcmd glass break "$hex"
  expect_partner 'glass: an impulse of [0-9.]+ m at \(' 5
  if pawait "glass: part [^ ]+ of $hex broke here at \\(.*\\): told" 6 >/dev/null; then
    told=$hex
    break
  fi
done
[ -n "$told" ] || fail "the partner's game told no break of what it broke (${#glass_found[@]} found, $tries tried)"
note "the partner broke $told"
# Our game breaks it out there (its entity in our world), else says why
# the break waits (Objects.reds, Wait): one not in our world at this
# distance waits for our V, which then comes within reach to see it shown
# (the queue's own check; the break reached us, the engine had not streamed
# its entity in: 2026-12-21, the host logged nothing then).
if await "glass: player [0-9]+ broke part [^ ]+ of $told: fractured here, [0-9]+ m from our V" 10 >/dev/null; then
  echo "  ok: our game shows $told broken, $far m off"
  reject 'which waited for us'
else
  waits=$(since | grep -E "glass: player [0-9]+ broke part [^ ]+ of $told: waits, " | tail -1 || true)
  [ -n "$waits" ] || fail "our game said nothing of the partner's break of $told (neither shown nor waiting)"
  [[ $waits == *"not in our world"* ]] || fail "our game did not show $told broken: ${waits#*waits, }"
  note "our game does not hold $told $far m off: its break waits for our V"
  # Back where the glass was found, which has ground: 40 m from it toward a
  # fixture had none (never staged, 2026-12-27).
  at "$gx $gy $gz $yaw"
  # Triggered by the queue's try, or broken as it streamed in by the
  # session's record of its pieces before that try (Props.reds: "broke
  # this session, whole here again", 2026-12-21).
  expect "glass: player [0-9]+ broke part [^ ]+ of $told, which waited for us: (triggered|fractured) here" 15
fi
# Broken on both games, as each game's own part says.
mark
cmd glass at "$told"
expect "glass: $told \\(.*\\) at .*: [1-9][0-9]* part\\(s\\), [1-9][0-9]* fractured" 5
pmark
pcmd glass at "$told"
expect_partner "glass: $told \\(.*\\) at .*: [1-9][0-9]* part\\(s\\), [1-9][0-9]* fractured" 5
pause 2 # settle: the screenshot shows the pane broken
shot pair-glass-far
cmd glass
expect 'objects: [0-9]+ break\(s\) told, [1-9][0-9]* replayed' 5
compare glass
reject 'watchdog: game thread silent'
