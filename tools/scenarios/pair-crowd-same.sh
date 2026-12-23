# Two games 12 m apart across a crowded street, each V facing the other: every person and car drawn within 30 m of either V is on both screens; one drawn on one game only for 2 s or more fails it, named with each game's reason
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# The first trailer's split shot (0.4.0, kabuki-east-road at night, the Vs
# 12 m apart, each looking at the other): a woman walked up to the host's
# V on the guest's screen only (npcs.md, "The same people on both screens"). Both
# games' `npc list` and `street list` (scripts only: any DLL) every 1.5 s or
# so, from the partner's arrival (the burst of its own world streaming in)
# and then for LISTS more (default 40) with both Vs facing each other;
# tools/npc-compare.py and tools/street-compare.py --persist 2 on them
# (compare-npcs.txt, compare-street.txt here). An NPC or car of one game
# missing on the other in lists 2 s apart or more fails, with the reasons
# the lists give: the owner's own unshared one (held back soon in sight,
# unlisted crowd, the budget, unplaced…) or the other's proxy (no body,
# loading, put off). WHERE: a fixture (default kabuki-east-road); APART:
# metres between the Vs (default 12).
# To look at: the same passers-by and cars on both screens.
ensure host
at "${WHERE:-kabuki-east-road}"
read -r hx hy hz hyaw <<<"$(spot "${WHERE:-kabuki-east-road}")"
partner_join
pmark
mark
# lists N: both games' NPCs and cars, N times, about 1.5 s apart.
lists() {
  local _
  for _ in $(seq 1 "$1"); do
    cmd npc list
    pcmd npc list
    cmd street list
    pcmd street list
    pause 1
  done
}
# The arrival: the partner's own world streams in beside our V.
lists 8
# APART m ahead of our V (its fixture's yaw: forward is +Y turned by it),
# the partner's V faces ours; any place it settles counts.
read -r px py pyaw < <(awk -v x="$hx" -v y="$hy" -v w="$hyaw" -v d="${APART:-12}" 'BEGIN { r = w * atan2(1, 1) / 45; printf "%.2f %.2f %.1f\n", x - sin(r) * d, y + cos(r) * d, w + 180 }')
from=$(psettled_lines)
pcmd teleport "$px $py $hz $pyaw"
await_settled partner "$from" "" "" "" 60 >/dev/null || fail "the partner's V did not settle ${APART:-12} m from ours within 60 s"
# Each V turned to the other where they stand.
query here position
pquery there position
read -r yaw pback gap < <(awk -v h="$here" -v t="$there" 'BEGIN { split(h, a, " "); split(t, b, " "); dx = b[1] - a[1]; dy = b[2] - a[2]; c = 45 / atan2(1, 1); printf "%.1f %.1f %.1f\n", atan2(-dx, dy) * c, atan2(dx, -dy) * c, sqrt(dx * dx + dy * dy) }')
note "the Vs $gap m apart"
from=$(settled_lines)
cmd teleport "$(cut -d' ' -f1-3 <<<"$here") $yaw"
await_settled ours "$from" "" "" "" 30 >/dev/null || fail "our V did not settle facing the partner within 30 s"
from=$(psettled_lines)
pcmd teleport "$(cut -d' ' -f1-3 <<<"$there") $pback"
await_settled partner "$from" "" "" "" 30 >/dev/null || fail "the partner's V did not settle facing ours within 30 s"
shotpair pair-crowd-same-facing
lists "${LISTS:-40}"
shotpair pair-crowd-same-end
pause 2 # settle: the last lists written on both games
synced
psynced
mkdir -p "$out"
since >"$out/host-lists.log"
psince >"$out/partner-lists.log"
status=0
python3 tools/npc-compare.py "$out/host-lists.log" "$out/partner-lists.log" --near 30 --persist 2 >"$out/compare-npcs.txt" 2>&1 || status=$?
grep -E '^(== all|== one-sided|  lasting)' "$out/compare-npcs.txt" | sed 's/^/  /' || true
cstatus=0
python3 tools/street-compare.py "$out/host-lists.log" "$out/partner-lists.log" --near 30 --persist 2 >"$out/compare-street.txt" 2>&1 || cstatus=$?
grep -E '^(== missing|  lasting)' "$out/compare-street.txt" | sed 's/^/  /' || true
[ "$status" = 0 ] || fail "people drawn on one game only for 2 s or more within 30 m of a V: $(grep -m1 '^  lasting' "$out/compare-npcs.txt" | sed 's/^  lasting: //')"
[ "$cstatus" = 0 ] || fail "cars drawn on one game only for 2 s or more within 30 m of a V: $(grep -m1 '^  lasting' "$out/compare-street.txt" | sed 's/^  lasting: //')"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
