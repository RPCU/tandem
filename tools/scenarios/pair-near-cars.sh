# Two games beside a busy street our game runs, both Vs at the kerb looking across it: the cars that pass the partner within 30 m have somebody at the wheel there
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Each moment of the partner's view is counted (`npc riders near`): cars told as
# driven, in its view, within 30 m, and in how many somebody is seen. A rider came
# 6.9 s after its car (2026-12-27: 3 of 12 near cars empty in the stills).
# To look at (near-cars-N, near-cars-N-partner): the same cars, somebody in both.
allow_fallback "corpse pose"
ensure host
partner_join
# no ground: both stood here in game, 2026-12-27
pat "${CARS_AT:--912 1850 36.2 180}"
# no ground: both stood here in game, 2026-12-27
at "${CARS_HOST:--915 1850 36.2 180}"
pause 15 # settle: the street full
pmark
end=$((SECONDS + ${CARS_FOR:-130}))
n=0
while ((SECONDS < end)); do
  n=$((n + 1))
  pcmd npc riders near
  ((n % 4)) || shotpair "near-cars-$((n / 4))"
  pause 0.5 # the cars drive on
done
read -r cars seen unseen untold < <(psince | grep -aoE 'npc riders near: [0-9]+ cars: [0-9]+ with somebody, [0-9]+ told and not seen, [0-9]+ with nobody told' |
  awk '{ c += $4; s += $6; u += $9; n += $14 } END { print c + 0, s + 0, u + 0, n + 0 }')
note "$cars cars near in $n looks: $seen with somebody, $unseen told and not seen, $untold with nobody told"
note "$(psince | grep -aoE '; [0-9]+ [^;]* at [0-9]+ m' | sed -E 's/[0-9]+( m from)/N\1/; s/^; [0-9]+ +([0-9]+ )?//; s/ at [0-9]+ m//' | sort | uniq -c | sort -rn | head -6)"
happened "$cars" 'cars past the partner within 30 m'
# At most one in ten with nobody.
expect_value "$((10 * (unseen + untold)))" '<' "$((cars + 1))"
