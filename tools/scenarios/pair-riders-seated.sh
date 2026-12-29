# Two games on a street with traffic, the partner put there anew three times: no NPC the host says sits in a car is seen standing on the partner's game while it waits for its seat, sampled once a second
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# A proxy's body stood through its car's roof until its turn to be seated,
# one a second for the whole game (rideseat, 2026-12-24: 2 to 3 s for most,
# 17 at worst). Read on the partner by `npc riders`: said to sit, and seen
# neither in a seat nor in the stance that sits, or upright in its seat by its
# hips (npcs::ReadHips; the stance alone passed riders that stood through the
# roof, 2026-12-26). One that fights is seen
# whether it sits or not, and left out.
# RIDERS_AT: the street; RIDERS_AWAY: where both Vs go in between, so that
# the street is made anew; RIDERS_SAMPLES (25) a visit.
# To look at (instance c): no upper body through a roof, no driver standing
# in the road behind its car.
ensure host
partner_join
street=${RIDERS_AT:-kabuki-market}
away=${RIDERS_AWAY:-drake-ave}
beside() { spot "$1" | awk '{ print $1 + 3, $2, $3, $4 }'; }
samples=0 said=0 seated=0 standing=0 kept=0 worst=0 with=0 who=''
for visit in 1 2 3; do
  at "$away"
  pat "$(beside "$away")"
  pause 8 # settle: the street left behind goes on both games
  at "$street"
  pat "$(beside "$street")"
  for _ in $(seq 1 "${RIDERS_SAMPLES:-25}"); do
    pmark
    pcmd npc riders
    line=$(pawait 'npc riders: [0-9]+ said to sit' 5) || fail "no answer to npc riders on the partner's game"
    n=$(sed -nE 's/.*npc riders: ([0-9]+) said to sit.*/\1/p' <<<"$line")
    s=$(sed -nE 's/.*, ([0-9]+) seen standing.*/\1/p' <<<"$line")
    q=$(sed -nE 's/.*: ([0-9]+) seen seated,.*/\1/p' <<<"$line")
    k=$(sed -nE 's/.*\(([0-9]+) upright in their seat\).*/\1/p' <<<"$line")
    kept=$((kept + ${k:-0}))
    samples=$((samples + 1))
    seated=$((seated + q))
    said=$((said + n))
    standing=$((standing + s))
    [ "$n" -eq 0 ] || with=$((with + 1))
    [ "$s" -le "$worst" ] || worst=$s
    [ "$s" -eq 0 ] || who+="visit $visit:$(sed -nE 's/.*seen standing(.*)/\1/p' <<<"$line" | tr -d '\r'); "
    pause 1 # settle: a loop: one sample a second
  done
done
note "riders: $samples samples, $with with riders said; $said rider sightings, $seated seen seated, $kept kept out of sight upright in their seat, $standing seen standing ($(awk -v a="$standing" -v b="$samples" 'BEGIN { printf "%.2f", a / b }') a sample, $worst at worst)"
[ -z "$who" ] || note "riders standing (npc ids): $who"
[ "$with" -ge 10 ] || fail "riders said in $with samples only: no traffic here (RIDERS_AT)"
# (313 seen seated of 438 on the build before the fix, 306 of 452 on the
# fix: a build that hides its riders for good has none standing either.)
# (Kept out of sight upright: seated too, by a pose that did not take.)
[ $((seated + kept)) -ge "${RIDERS_SEATED:-100}" ] || fail "$seated sighting(s) of a rider seated in $samples samples (want ${RIDERS_SEATED:-100}): no traffic here (RIDERS_AT), or riders that stay out of sight"
[ "$standing" -le "${RIDERS_STANDING:-0}" ] || fail "$standing sighting(s) of a rider standing on the partner's game, $worst at once"
shotpair pair-riders-seated
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
