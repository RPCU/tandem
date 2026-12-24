# Two games on a street with traffic, the Vs swapping places 78 m apart until 12 cars have been handed out from one game to the other: no giver's car left in its world untracked, no proxy spawned anew for a car just given, no street body gone
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# #1078 (traffic.md, "Several owners, and hand-overs": the check reads the
# shown list and each owner from one snapshot) and #1100 (a body given to
# another game's car at its spot kept by our car, cleaned away out of
# sight: `street body respawned`). The fixj series (pair-partner-riders six
# times, 2026-12-23) gave 12 hand-overs out in 18 minutes; 2 left the
# giver's car untracked and its proxy spawned again 3 s later.
# A car goes to the other game when its owner's V is over 80 m off and the
# other V within 55 m (crowd cars in their lane stay their game's): our V
# and the partner's swap SPOT_A and SPOT_B (default kabuki-market and
# kabuki-east-road, 78 m apart: the cars beyond each are over 80 m from
# the other) every SWAP_SECONDS (default 15), until HANDOVERS hand-overs out
# (default 12, both games' together) or HANDOVER_SECONDS (default 900).
# After each swap, each game's `street list`: its spawned bodies nobody
# tracks, 0 (two lists in a row with one fail).
# To look at: no car pops out or in where the Vs stand.
ensure host
a=${SPOT_A:-kabuki-market}
b=${SPOT_B:-kabuki-east-road}
at "$a"
partner_join
pat "$b"
pause 20 # settle: the street fills around both Vs and is shared (no line says it is full)
mark
pmark
# swap TO_OURS TO_PARTNER: the partner's teleport asked first, then ours;
# both settled there.
swap() {
  local from x y z
  read -r x y z _ <<<"$(spot "$2")"
  from=$(psettled_lines)
  pcmd teleport "$(spot "$2")"
  from=$(settled_before partner "$from")
  at "$1"
  await_settled partner "$from" "$x" "$y" "$z" 60 >/dev/null || fail "the partner's V did not settle at $2 within 60 s"
}
# untracked ours|partner: that game's spawned bodies nobody tracks, from a
# `street list` asked now, into $got; no count read fails (never a blind pass).
untracked() {
  local from
  if [ "$1" = ours ]; then
    synced
    from=$(since | wc -l)
    await_report 10 'street list: spawned bodies: ' street list
    got=$(since | tail -n +$((from + 1)) | sed -nE 's/.*street list: spawned bodies: .* ([0-9]+) nobody tracks.*/\1/p' | tail -1)
    [ -n "$got" ] || fail "our street list said no count of bodies nobody tracks (the line's words changed?)"
  else
    psynced
    from=$(psince | wc -l)
    await_preport 10 'street list: spawned bodies: ' street list
    got=$(psince | tail -n +$((from + 1)) | sed -nE 's/.*street list: spawned bodies: .* ([0-9]+) nobody tracks.*/\1/p' | tail -1)
    [ -n "$got" ] || fail "the partner's street list said no count of bodies nobody tracks (the line's words changed?)"
  fi
}
given() { grep -cE 'street: handover out: vehicle [0-9]+ to player [0-9]+' || true; }
start=$SECONDS swaps=0 out=0 here=$a
before_ours=0 before_partner=0
while ((out < ${HANDOVERS:-12} && SECONDS - start < ${HANDOVER_SECONDS:-900})); do
  if [ "$here" = "$a" ]; then
    swap "$b" "$a"
    here=$b
  else
    swap "$a" "$b"
    here=$a
  fi
  swaps=$((swaps + 1))
  pause "${SWAP_SECONDS:-15}"
  for who in ours partner; do
    untracked "$who"
    last=$before_ours
    [ "$who" = ours ] || last=$before_partner
    if [ "${got:-0}" -gt 0 ] && [ "$last" -gt 0 ]; then
      fail "$who: ${got} spawned vehicle body(ies) nobody tracks, two lists in a row (swap $swaps)"
    fi
    if [ "$who" = ours ]; then before_ours=${got:-0}; else before_partner=${got:-0}; fi
  done
  synced
  psynced
  out=$(($(since | given) + $(psince | given)))
  note "swap $swaps: $out hand-over(s) out so far ($(since | given) ours, $(psince | given) the partner's)"
done
note "$out hand-over(s) out in $swaps swaps, $((SECONDS - start)) s"
[ "$out" -ge "${HANDOVERS:-12}" ] || fail "only $out hand-over(s) out in $((SECONDS - start)) s ($swaps swaps; want ${HANDOVERS:-12})"
pause 5 # settle: the last givers' checks run past the 1 s guard (JustGiven) and a missing proxy's 3 s
synced
psynced
# For each car given: on its giver, never an orphan nor a proxy spawned for
# it afterwards; on its taker, its body never gone.
for who in ours partner; do
  if [ "$who" = ours ]; then log=$(since); else log=$(psince); fi
  # harness: zero: these lines were counted above (HANDOVERS, 12 at least, or the run fails)
  while read -r id; do
    [ -n "$id" ] || continue
    after=$(awk -v id="$id" 'index($0, "street: handover out: vehicle " id " ") { on = 1 } on' <<<"$log")
    ! has -E "street: check: vehicle $id is no longer shared: proxy removed" <<<"$after" || fail "$who gave vehicle $id and then took its body for an orphan (left untracked)"
    ! has -E "street: check: vehicle $id is shared and had no proxy: spawned" <<<"$after" || fail "$who gave vehicle $id and then spawned a proxy of it anew"
  done <<<"$(sed -nE 's/.*street: handover out: vehicle ([0-9]+) to player.*/\1/p' <<<"$log" | sort -u)"
done
reject "street: check: vehicle [0-9]+.s body was gone for [0-9.]+ s: spawned again"
reject_partner "street: check: vehicle [0-9]+.s body was gone for [0-9.]+ s: spawned again"
shotpair pair-street-handovers
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
