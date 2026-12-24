# Two games in Kabuki, where a community entry places several NPCs under one name (three of a gang at a corner): each game's own copies, shared before the areas meet, pair one to one, nobody is shown twice and nothing says "placed entry shared"; one of three alike killed in our game is kept out of the partner's world when it comes by later, the other two standing
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# #1073 (regions.md §3, community entries; 2026-12-23 10:16:49: npcs 126 to
# 128 of one entry at a Kabuki corner shared one placed id, the "placed
# entry shared" notice on every drive through Kabuki). Its three proofs:
# 1. both games share their own copies of the entries around WHERE (default
#    kabuki-market) apart (over 150 m from each other, each within 100 m
#    of the entry), then the partner comes up to our V: each of its twin
#    lines ("the same placed NPC") names another NPC on both sides (one to
#    one), and no proxy has a shown body of its record within 1 m of it
#    for 21 s or more on either game (a new one of ours held back in
#    sight walks on 20 s at most before it fades);
# 2. we announce an entry's NPCs under member ids of their own (indices
#    in our own share of 64, none twice): one of 3 or more, not the first, killed in our
#    game (the partner's lethal punch on its proxy);
# 3. both Vs gone 510 m off (AWAY, default drake-ave), the partner back
#    alone: its copy of that entry is kept out once (`ledger: placed npc
#    ENTRY died in player 1's game: our copy is kept out`), the others of
#    it shown.
# The two spots of 1 are found in game: places NPCs stood on (`npc list`)
# 60 to 92 m from the entry, the two 160 m or more apart, each tried until
# a V stands there (PLACED_OURS, PLACED_PARTNER: "X Y Z" instead).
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
  local kind n record entry member _ state
  while read -r kind n record entry member _ _ _ state; do
    [ "$kind" = ours ] && [ "$entry" = "$2" ] || continue
    echo "$((16#$member - 16#$entry)) $n $state"
  done <<<"$1"
}
# doubles ROWS: "KEY RECORD" for each proxy with another shown body of its
# record (ours, our own unshared shown, or another proxy) within 1 m.
# shellcheck disable=SC2016 # awk's own fields
doubles() {
  local program
  program='$9 == "alive" || $9 == "shown" { k[++n] = $1; id[n] = $2; r[n] = $3; x[n] = $6; y[n] = $7; z[n] = $8 }'
  program+=' END { for (i = 1; i <= n; i++) if (k[i] == "proxy") for (j = 1; j <= n; j++)'
  program+=' if (j != i && r[j] == r[i] && (k[j] != "proxy" || j > i) && (x[i] - x[j]) ^ 2 + (y[i] - y[j]) ^ 2 + (z[i] - z[j]) ^ 2 < 1)'
  program+=' print id[i] "-" (k[j] == "own" ? "own" : id[j]), r[i] }'
  awk "$program" <<<"$1"
}
# grounds: "X Y Z" where the partner's NPCs stood, from its `npc list` now,
# into $got.
grounds() {
  local from
  psynced
  from=$(psince | wc -l)
  await_preport 10 'npc list: [0-9]+ ours, ' npc list
  got=$(psince | tail -n +$((from + 1)) | sed -nE 's/.*npc list: ([0-9]+ ours|[0-9]+ proxy|own) [^ ]+ at (-?[0-9.]+) (-?[0-9.]+) (-?[0-9.]+) (alive|unshared).*/\2 \3 \4/p' | sort -u)
}
# ptry X Y Z: the partner's V there (within 4 m, 3 m of the height): 0,
# else 1 (no ground there: skipped).
ptry() {
  local from line status=0 sz
  from=$(psettled_lines)
  pcmd teleport "$1 $2 $3 0"
  from=$(settled_before partner "$from")
  line=$(await_settled partner "$from" "$1" "$2" "$3" 20 first) || status=$?
  [ "$status" = 0 ] || return 1
  sz=$(awk '{ for (i = 1; i < NF; i++) if ($i == "at") { print $(i + 3); exit } }' <<<"$line")
  awk -v a="${sz:-0}" -v b="$3" 'BEGIN { exit !((a - b) ^ 2 < 9) }'
}
# Proof 1. The partner alone at WHERE: its own copies shared, the entry
# found, and the ground around it.
pat "${WHERE:-kabuki-market}"
pause 20 # settle: the street streams in and the partner shares it (no line says it is full)
placed partner
theirs=$got
list=$(entries "$theirs" 2)
note "the partner's entries of 2 or more at ${WHERE:-kabuki-market}: $(tr '\n' ';' <<<"$list")"
[ -n "$list" ] || fail "no community entry with 2 or more NPCs the partner runs at ${WHERE:-kabuki-market} (a spot without one)"
grounds
ground=$got
# Two spots 60 to 92 m from the entry, 160 m or more apart, the pair whose
# farther spot is nearest the entry first (a game streams a community's
# people to some 85 m: at 90.5 m ours had none of them, niwaki-plaza
# 2026-12-24): "OX OY OZ PX PY PZ" a line. The largest entry that has them
# (niwaki-plaza's first had none, its third has: 2026-12-24).
while read -r entry count ex ey ez; do
  # shellcheck disable=SC2016 # awk's own fields
  pairs=$(awk -v ex="$ex" -v ey="$ey" -v ez="$ez" '{ d = sqrt(($1 - ex) ^ 2 + ($2 - ey) ^ 2); h = $3 - ez; if (d >= 60 && d <= 92 && h * h < 100) { x[++n] = $1; y[n] = $2; z[n] = $3; r[n] = d } }
  END { for (i = 1; i <= n; i++) for (j = 1; j <= n; j++) { s = sqrt((x[i] - x[j]) ^ 2 + (y[i] - y[j]) ^ 2); if (s >= 160) printf "%05.1f %s %s %s %s %s %s\n", (r[i] > r[j] ? r[i] : r[j]), x[i], y[i], z[i], x[j], y[j], z[j] } }' <<<"$ground" | sort | cut -d' ' -f2- | head -6)
  [ -z "$pairs" ] || break
done <<<"$list"
[ -n "$entry" ] || read -r entry count ex ey ez <<<"$(head -1 <<<"$list")"
if [ -n "${PLACED_OURS:-}" ] && [ -n "${PLACED_PARTNER:-}" ]; then
  pairs="$PLACED_OURS $PLACED_PARTNER"
fi
[ -n "$pairs" ] || fail "no two places NPCs stood on 60 to 92 m from entry $entry and 160 m apart ($(wc -l <<<"$ground") places listed): PLACED_OURS, PLACED_PARTNER"
# A pair counts once both games run some of the entry from it: a game
# that has not streamed the entry in from its spot has nothing to share
# (the staging's, not the share's); then the next pair.
apart='' stood=''
while read -r ox oy oz px py pz; do
  [ -n "$ox" ] || continue
  ptry "$px" "$py" "$pz" || {
    note "no ground for the partner at $px $py $pz: skipped"
    continue
  }
  at "$ox $oy $oz 0" try || continue
  stood="$ox $oy $oz / $px $py $pz"
  pause 20 # settle: each game's own copies of the entry streamed in and shared, the two unlinked (no line says it is full)
  placed ours
  ours=$got
  placed partner
  theirs=$got
  note "before the meeting from $stood: ours $(members "$ours" "$entry" | tr '\n' ';') the partner's $(members "$theirs" "$entry" | tr '\n' ';')"
  if [ -n "$(members "$ours" "$entry")" ] && [ -n "$(members "$theirs" "$entry")" ]; then
    apart=$stood
    break
  fi
  note "entry $entry not run by both games from there (not streamed in at one spot): the next pair"
done <<<"$pairs"
[ -n "$stood" ] || fail "neither V stood at any of the spots found around entry $entry"
[ -n "$apart" ] || fail "from no pair of spots around entry $entry did both games run its people (the last: $stood): both copies were not shared before the meeting"
note "apart: our V at ${apart% / *}, the partner's at ${apart#* / }, entry $entry ($count) at $ex $ey $ez"
happened "$(members "$theirs" "$entry" | grep -c . || true)" 'people of one entry run by both games as they met'
# The meeting: the partner beside the entry, 60 to 92 m from our V (linked
# under 150 m, not inside our region).
mark
pmark
pat "${WHERE:-kabuki-market}"
# Each double seen in the last sample, "KEY@SECONDS" (when first seen in a
# row of samples).
start=$SECONDS doubled=" " samples=0
while ((SECONDS - start < ${MEET_SECONDS:-60})); do
  samples=$((samples + 1))
  now=" "
  for who in ours partner; do
    placed "$who"
    rows=$got
    while read -r key record; do
      [ -n "$key" ] || continue
      key="$who:$key"
      since_at=$SECONDS
      for e in $doubled; do [ "${e%@*}" = "$key" ] && since_at=${e#*@}; done
      now+="$key@$since_at "
      ((SECONDS - since_at < 21)) || fail "$record shown twice on $who's game for 21 s or more ($key: a proxy and another body of its record within 1 m)"
    done <<<"$(doubles "$rows")"
  done
  doubled=$now
  pause 3 # settle: a sample every 3 s or so (both lists asked above)
done
synced
psynced
twins=''
for who in ours partner; do
  if [ "$who" = ours ]; then log=$(since); else log=$(psince); fi
  pairs=$(sed -nE "s/.*regions: our npc ([0-9]+) is the twin of player [0-9]+'s ([0-9]+) \\(the same placed NPC\\).*/\\1 \\2/p" <<<"$log")
  note "$who: $(grep -c . <<<"$pairs") twin(s) by placed id"
  [ -z "$(cut -d' ' -f1 <<<"$pairs" | sort | uniq -d)" ] || fail "an NPC of $who's game was the twin of two: $(tr '\n' ';' <<<"$pairs")"
  [ -z "$(cut -d' ' -f2 <<<"$pairs" | sort | uniq -d)" ] || fail "a proxy on $who's game took two of its copies: $(tr '\n' ';' <<<"$pairs")"
  twins+="$pairs"$'\n'
done
[ -n "$(sed '/^$/d' <<<"$twins")" ] || fail "no twin by placed id on either game when the areas met ($samples samples)"
note "the meeting: $samples samples in $((SECONDS - start)) s, no one shown twice for 21 s"
shotpair pair-placed-members-met
# Proof 2. Back to one owner: the partner away, our V at WHERE, its NPCs
# ours; an entry of 3 or more, one not the first killed in our game.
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
pat "${WHERE:-kabuki-market}"
await_preport 20 "npc placed: proxy $victim " npc placed
pcmd npc punch 0 npc "$victim"
expect_partner 'npc punch: [0-9]+ ' 10
expect "ledger: placed npc .* died in player [0-9]+.s game at" 20
note "killed: npc $victim of entry $entry ($count)"
# Proof 3. Both away, then the partner alone at the entry.
pat "${AWAY:-drake-ave}"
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
