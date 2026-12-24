# A partner changes its jacket and back three times, once more within a second, then its whole outfit and back: its puppet wears the right clothes each time, what stays on is never taken off, nothing is worn twice and its inventory does not grow
# shellcheck shell=bash disable=SC2317,SC2154
# The puppet keeps one copy of each garment for good (Outfit.reds
# WearPreview), so a garment that comes back is the same copy put on again:
# asked while its slot is still being emptied, the engine might refuse it
# (the change within a second), and nothing would ask again.
# To look at (partner-clothes-0 to -10): each picture's jacket is its line's in
# clothes.txt, no part of the body bare that a garment covers, nothing doubled.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body male --look random --seed 7 --dress 25
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: their look \([1-9][0-9]* keys scheduled' 30
expect 'look: entity [0-9a-f]+ dressed \([1-9][0-9]* keys\)' 15
pause 3 # settle: its first clothes in their slots
mkdir -p "$out"
changes=10
# The slots' records as the partner's list has them: sorted the same way, our
# own game's underwear (a censored one's) left out.
sorted() { tr ' ' '\n' <<<"$1" | grep -v 'Underwear_Basic' | LC_ALL=C sort | tr '\n' ' '; }
query watching clothes watch
expect_value "$watching" = watched
query worn clothes worn
shot partner-clothes-0
echo "0: $(sorted "$worn")" >"$out/clothes.txt"
seen=0
longest=0
for change in $(seq 1 "$changes"); do
  expect_peer "dress: change $change of $changes, " 60
  line=$(tail -n +$((peer_mark + 1)) "$peer_log" | grep -aE "dress: change $change of $changes, " | tail -1)
  what=$(sed -E 's/.*of [0-9]+, ([^:]*): .*/\1/' <<<"$line")
  # Asked back within a second: judged with the change that follows.
  [ "$change" != 7 ] || continue
  want=$(sorted "$(sed -E 's/.*of [0-9]+, [^:]*: //' <<<"$line")")
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    query worn clothes worn
    [ "$(sorted "$worn")" != "$want" ] || break
    sleep 0.5
  done
  [ "$(sorted "$worn")" = "$want" ] || fail "change $change ($what): the puppet wears $(sorted "$worn"), not $want"
  pause 1 # settle: the garment's meshes drawn
  shot "partner-clothes-$change"
  echo "$change, $what: $want" >>"$out/clothes.txt"
  query moves clothes moves
  read -r _ off _ on _ bare _ missing <<<"$moves"
  [ "$missing" = 0 ] || fail "change $change ($what): $missing slot(s) left empty ($moves)"
  # One garment at a time but for the outfits: the rest is left on.
  most=1
  [ "$change" != 8 ] || most=2
  [ "$change" -lt 9 ] || most=9
  ((off <= most && on <= most)) || fail "change $change ($what): $off slot(s) emptied, $on filled, where $most would do"
  ((bare <= longest)) || longest=$bare
  query pack clothes pack
  read -r count _ twice <<<"$pack"
  [ "$twice" = 0 ] || fail "change $change ($what): $twice garment(s) twice in its inventory"
  # Both jackets have been worn after the second change: no more after it.
  [ "$change" != 2 ] || jackets=$count
  [ "$change" -le 2 ] || [ "$change" -gt 8 ] || [ "$count" = "$jackets" ] ||
    fail "change $change ($what): $count garments in its inventory, $jackets after the second change"
  seen=$((seen + 1))
  echo "  ok: change $change ($what): $moves; $pack in its inventory"
done
[ "$longest" -le 2000 ] || fail "a slot stood empty for $longest ms between two garments"
happened "$(tail -n +$((peer_mark + 1)) "$peer_log" | grep -cE 'dress: change [0-9]+ of ' || true)" 'changes of clothes sent by the partner'
note "$seen of them seen on the puppet (one is undone within a second); a slot empty for $longest ms at most; $count garments kept"
reject 'watchdog: game thread silent'
