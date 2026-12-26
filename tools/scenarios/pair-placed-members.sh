# Two games in Kabuki, where a community entry places several NPCs under one name (three of a gang at a corner): each is shared under a member id of its own; one of three alike killed in our game is kept out of the partner's world when it comes by later, the other two standing
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# #1073 (regions.md §3, community entries; 2026-12-23 10:16:49: npcs 126 to
# 128 of one entry at a Kabuki corner shared one placed id, the "placed
# entry shared" notice on every drive through Kabuki). Its two proofs:
# 1. we announce an entry's NPCs under member ids of their own (indices
#    in our own share of 64, none twice): one of 3 or more at WHERE (default
#    kabuki-market), not the first, killed in our game (the partner's lethal
#    punch on its proxy);
# 2. both Vs gone 510 m off (AWAY, default drake-ave), the partner back
#    alone: its copy of that entry is kept out once (`ledger: placed npc
#    ENTRY died in player 1's game: our copy is kept out`), the others of
#    it shown.
# Each person once as two Vs meet at a corner: pair-placed-once and
# pair-placed-host-comes. Both games' copies shared before a meeting is not
# staged here: a game has a community's people to some 80 m of its V (there at
# 79.7 m, none at 83.4 m) and two games are linked under 150 m (kLinkIn), so
# only two Vs exactly opposite, 150 to 160 m apart, both run an entry (three
# tries on 2026-12-24, none did). The pairing one to one is proven in core
# (tests/ledger_test.cpp, "twins: the members of one community entry").
# To look at: the corner's gang on both screens, each person once.
ensure host
at "${AWAY:-drake-ave}"
partner_join
# placed_rows: "KIND N RECORD ENTRY MEMBER X Y Z STATE" a line, from
# `npc placed` lines.
placed_rows() { sed -nE 's/.*npc placed: (ours|proxy|own) ([0-9]+) ([^ ]+) entry ([0-9a-f-]+) member ([0-9a-f-]+) at (-?[0-9.]+) (-?[0-9.]+) (-?[0-9.]+) ([a-z]+).*/\1 \2 \3 \4 \5 \6 \7 \8 \9/p'; }
# placed ours|partner: that game's placed NPCs, asked now, into $got
# (placed_rows; a function's fail ends the scenario only out of a $(...)).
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
# entries ROWS MIN: "ENTRY COUNT X Y Z" for each entry with MIN or more
# members alive that this game runs (X Y Z: the first's place), the
# largest first.
entries() {
  awk -v min="$2" '$1 == "ours" && $9 == "alive" { n[$4]++; if (!($4 in x)) { x[$4] = $6; y[$4] = $7; z[$4] = $8 } }
    END { for (e in n) if (n[e] >= min) print e, n[e], x[e], y[e], z[e] }' <<<"$1" | sort -k2,2nr
}
# members ROWS ENTRY: "INDEX N STATE" for each member of ENTRY this game
# runs (INDEX: its member id less the entry's).
members() {
  local kind n entry member _ state
  while read -r kind n _ entry member _ _ _ state; do
    [ "$kind" = ours ] && [ "$entry" = "$2" ] || continue
    echo "$((16#$member - 16#$entry)) $n $state"
  done <<<"$1"
}
# Proof 1. The partner away, our V at WHERE, its NPCs ours; an entry of 3 or
# more, one not the first killed in our game.
pat "${AWAY:-drake-ave}"
at "${WHERE:-kabuki-market}"
pause 20 # settle: our own copies streamed in and shared (no line says it is full)
placed ours
ours=$got
list=$(entries "$ours" 3)
note "our entries of 3 or more: $(tr '\n' ';' <<<"$list")"
[ -n "$list" ] || fail "no community entry with 3 or more NPCs we run at ${WHERE:-kabuki-market}"
read -r entry count _ <<<"$(head -1 <<<"$list")"
indices=$(members "$ours" "$entry")
note "entry $entry: $(tr '\n' ';' <<<"$indices")"
[ -z "$(cut -d' ' -f1 <<<"$indices" | sort | uniq -d)" ] || fail "two NPCs of entry $entry under one member id: $(tr '\n' ';' <<<"$indices")"
awk '$1 < 0 || $1 >= 16384 { bad = 1 } END { exit bad }' <<<"$indices" || fail "a member id of entry $entry outside its 16384 (256 players' 64): $(tr '\n' ';' <<<"$indices")"
victim=$(awk '$1 > 0 && $3 == "alive" { print $2; exit }' <<<"$(sort -n <<<"$indices")")
[ -n "$victim" ] || fail "entry $entry has no member alive past its first: $(tr '\n' ';' <<<"$indices")"
pat "$(spot "${WHERE:-kabuki-market}" | awk '{ print $1 + 3, $2, $3, $4 }')" # (2026-12-24) never on our V's spot
await_preport 20 "npc placed: proxy $victim " npc placed
mark
pmark
pcmd npc punch 0 npc "$victim"
expect_partner 'npc punch: [0-9]+ ' 10
expect "ledger: placed npc .* died in player [0-9]+.s game at" 20
note "killed: npc $victim of entry $entry ($count)"
happened "$count" 'people of one entry, each under a member id of its own, one of them killed'
# Proof 2. Both away, then the partner alone at the entry.
pat "$(spot "${AWAY:-drake-ave}" | awk '{ print $1 + 3, $2, $3, $4 }')" # (2026-12-24) never on our V's spot
at "${AWAY:-drake-ave}"
pause 10 # settle: the corner's NPCs gone from both worlds (no line says when)
pmark
pat "${WHERE:-kabuki-market}"
pause 20 # settle: the partner's own copies streamed in, one kept out (no line says when)
placed partner
theirs=$got
psynced
kept=$(psince | grep -cE "ledger: placed npc UNKNOWN: 0x[0-9A-F]+ died in player [0-9]+.s game: our copy is kept out" || true)
mine=$(psince | sed -nE 's/.*ledger: placed npc UNKNOWN: 0x([0-9A-F]+) died in player [0-9]+.s game: our copy is kept out.*/\1/p' | while read -r h; do [ $((16#$h)) = $((16#$entry)) ] && echo "$h"; done | grep -c . || true)
standing=$(awk -v e="$entry" '$4 == e && ($9 == "alive" || $9 == "shown") { n++ } END { print n + 0 }' <<<"$theirs")
note "the partner back alone: $mine of entry $entry kept out ($kept in all), $standing of it standing"
[ "$mine" = 1 ] || fail "the partner kept $mine of entry $entry out (want 1, after one of its $count died)"
[ "$standing" -ge $((count - 1)) ] || fail "only $standing of entry $entry stand on the partner (want $((count - 1)) of $count)"
shotpair pair-placed-members-kept
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
