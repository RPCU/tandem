# Two games: the partner stands alone at a corner whose people its game runs, then the host comes: each of them stands there once on the host's screen; one of them killed (the stall keeper, when there is one) is still gone when the host has left and come back
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs: where no region covers the host, its own copy of a placed NPC the
# partner runs, and of one dead in the session, was put on the list to be
# held back and forgotten in the same round (rc-041c; mended by #1125): two
# of one guard on the host's screen for good, a dead stall keeper alive
# again. By state (`npc placed`), not by the "held back" lines: the fault
# wrote one too. One in sight may walk on for 20 s before it fades: 25 s are
# given. The dead one is a weaker proof for a vendor: the vendors' own watch hides
# him by another way as he streams in.
# To look at: the corner on the host's screen, each person once
# (pair-placed-host-comes-both), the dead one's place empty (-back).
where=${WHERE:-kabuki-market} away=${AWAY:-drake-ave}
ensure host
at "$away"
partner_join
# "KIND N RECORD ENTRY MEMBER X Y Z STATE" a line, from `npc placed` lines
# (KIND: ours, proxy, or own: our own copy that nobody shares).
placed_rows() { sed -nE 's/.*npc placed: (ours|proxy|own) ([0-9]+) ([^ ]+) entry ([0-9a-f-]+) member ([0-9a-f-]+) at (-?[0-9.]+) (-?[0-9.]+) (-?[0-9.]+) ([a-z]+).*/\1 \2 \3 \4 \5 \6 \7 \8 \9/p'; }
# placed ours|partner: that game's placed NPCs, asked now, into $got.
placed() {
  local from
  if [ "$1" = ours ]; then
    synced
    from=$(since | wc -l)
    await_report 10 'npc placed: [0-9]+ ours, ' npc placed
    got=$(since | tail -n +$((from + 1)) | placed_rows)
  else
    psynced
    from=$(psince | wc -l)
    await_preport 10 'npc placed: [0-9]+ ours, ' npc placed
    got=$(psince | tail -n +$((from + 1)) | placed_rows)
  fi
}
# standing ROWS X Y Z RECORD [own]: how many bodies of RECORD (our own
# world's only) stand within 1 m of there: a gang's may be alike, 2 m apart.
standing() {
  awk -v x="$2" -v y="$3" -v z="$4" -v r="$5" -v k="${6:-}" '($9 == "alive" || $9 == "shown") && $3 == r && (k == "" || $1 == k) && ($6 - x) ^ 2 + ($7 - y) ^ 2 + ($8 - z) ^ 2 < 1 { n++ } END { print n + 0 }' <<<"$1"
}
# bodies ROWS THEIRS: "ENTRY N" a line: how many living bodies of each entry
# the partner runs (THEIRS, its own rows) our screen has in ROWS, its
# proxies and our own world's copies shown, wherever they stand.
bodies() { awk 'NR == FNR { if ($1 == "ours") { of[$2] = $4; there[$4] = 1 } next }
  $1 == "proxy" && $9 == "alive" && ($2 in of) { n[of[$2]]++ }
  $1 == "own" && $9 == "shown" && ($4 in there) { n[$4]++ }
  END { for (e in n) print e, n[e] }' <(printf '%s\n' "$2") <(printf '%s\n' "$1"); }
# ---- the partner alone there: its game runs the corner's people ----
pat "$where"
pause 25 # settle: the street streams in and the partner's game shares its people (no line says it is full)
placed partner
theirs=$(awk '$1 == "ours" && $9 == "alive"' <<<"$got")
note "the partner runs $(grep -c . <<<"$theirs") placed NPC(s) at $where"
[ -n "$theirs" ] || fail "the partner's game runs no placed NPC at $where"
pmark
pcmd vendor near
keeper=$(pawait 'vendor: near .* entity [0-9a-f]+ at ' 5 | sed -nE 's/.* entity ([0-9a-f]+) at .*/\1/p' || true)
# ---- the host comes ----
at "$where"
pause 25 # settle: our own copies stream in, and one in sight walks on 20 s at most before it fades
placed ours
here=$got
# Those of them our own world has a copy of too: only these can stand twice.
twins=$(awk 'NR == FNR { if ($1 == "own") own[$4] = 1; next } ($4 in own)' <(printf '%s\n' "$here") <(printf '%s\n' "$theirs"))
note "$(grep -c . <<<"$twins") of them have a copy of our own world's here"
[ -n "$twins" ] || fail "not decided: our world has no copy of any NPC the partner runs at $where"
# "ENTRY N": how many people an entry places: as many as the larger of the
# two worlds has (one of ours alone may have a member the other lacks).
most=$(awk 'NR == FNR { if ($1 == "ours" && $9 == "alive") a[$4]++; next } $1 == "own" && $9 != "dead" { b[$4]++ }
  END { for (e in a) print e, (b[e] > a[e] ? b[e] : a[e]) }' <(printf '%s\n' "$theirs") <(printf '%s\n' "$here"))
staged
shot pair-placed-host-comes-both
# More bodies than people: a double, wherever it walked or sits.
over() { awk 'NR == FNR { most[$1] = $2; next } $2 > most[$1] { print "entry " $1 ": " $2 " bodies of " most[$1] }' \
  <(printf '%s\n' "$most") <(bodies "$here" "$theirs"); }
# And one beside its proxy. Both twice in a row, 3 s apart: one on its way
# out is no double.
twice() { while read -r _ n record _ _ x y z _; do
  [ "$(standing "$here" "$x" "$y" "$z" "$record" own)" = 0 ] || echo "$record (npc $n)"
done < <(awk '$1 == "proxy" && $9 == "alive"' <<<"$here"); }
first=$(twice) many=$(over)
pause 3 # settle: between the two samples
placed ours
here=$got
both=$(comm -12 <(sort <<<"$first") <(twice | sort) | sed '/^$/d')
over=$(comm -12 <(sort <<<"$many") <(over | sort) | sed '/^$/d')
[ -z "$over" ] || fail "more bodies on the host's screen than people: $(tr '\n' ';' <<<"$over")"
[ -z "$both" ] || fail "standing twice on the host's screen: $(tr '\n' ';' <<<"$both")"
seen=$(awk 'NR == FNR { id[$2] = 1; next } $1 == "proxy" && $9 == "alive" && ($2 in id)' <(printf '%s\n' "$twins") <(printf '%s\n' "$here") | grep -c . || true)
note "$seen of them on our screen, each once"
expect_value "$seen" '>=' 1
# ---- one of them killed; the host leaves and comes back ----
victim=$(awk -v k="${keeper:-none}" '$4 == k { print; exit }' <<<"$twins")
# (Else one alone in its entry: any body of it later is the dead one's.)
[ -n "$victim" ] || victim=$(awk 'NR == FNR { most[$1] = $2; next } most[$4] == 1 { print; exit }' <(printf '%s\n' "$most") <(printf '%s\n' "$twins"))
[ -n "$victim" ] || victim=$(head -1 <<<"$twins")
read -r _ id record entry _ x y z _ <<<"$victim"
note "killed: npc $id, $record$([ "$entry" != "${keeper:-none}" ] || echo ' (a stall keeper)')"
pmark
mark
cmd npc punch 0 npc "$id"
expect 'npc punch: [0-9]+ ' 10
expect_partner "npcs: $id died" 15
expect 'ledger: placed npc .* died in player [0-9]+.s game' 20
at "$away"
pause 10 # settle: the corner's people gone from our world (no line says when)
at "$where"
pause 25 # settle: our own copies stream in again
placed ours
[ "$(grep -c '^proxy .* alive$' <<<"$got" || true)" -gt 0 ] || fail "not decided: none of the partner's placed NPCs is back on our screen"
again=$(standing "$got" "$x" "$y" "$z" "$record")
back=$(bodies "$got" "$theirs" | awk -v e="$entry" '$1 == e { print $2 }')
left=$(($(awk -v e="$entry" '$1 == e { print $2 }' <<<"$most") - 1))
note "entry $entry: ${back:-0} body(ies) on our screen, $left left alive"
shot pair-placed-host-comes-back
expect_value "$again" = 0
expect_value "${back:-0}" '<=' "$left"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
