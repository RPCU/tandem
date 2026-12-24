# A V made for the join, a guest in the host's world: after its save in the session, what it gains next still reaches its record on disk within seconds, so a crash loses none of it
# spends the game: the new V's world is no test save; saves = off keeps the instance's own untouched, and the next scenario's start loads it again
# shellcheck shell=bash disable=SC2317,SC2154,SC2034,SC1091,SC2016 # (dir: tools/scenario.sh's; new_v_ready: read by the scenario it sources)
# docs/architecture/progression.md, "A guest's save in a session". A guest's
# record is written every 5 s, on the world's clock. The guest's save took
# its time from the game's run instead: a V whose world is younger than the
# run (the boot, the menus, the character creation) wrote no record after
# its save until its world caught up, minutes later (#1081). hostworld-save
# and hostworld-crash play an old save, whose clock is far ahead: they pass
# with the fault. Here the V is new, made as coop-new-guest makes it (its
# checks run too), and its clock must be 120 s or more behind the run at
# the save, else this fails as having proven nothing. The record is read on
# the game machine's disk: with the save's gain at once, with the later one
# within 20 s, and still with it once the game is killed. (Not loaded again:
# a test game never saves this V, so no save of its own is there to give the
# record to: hostworld-crash and hostworld-saved-home do that. That this V
# is in the host's world at all is the test game's too: it counts its disk
# as its own world, progress::OwnSaveOnDisk.)
ensure host host_world=on
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
new_v_ready=1
source tools/scenarios/coop-new-guest.sh
expect 'home: in the host.s world; our V.s record begins' 60
# record_money: the eddies in our V's record on disk ("none": no record;
# more than one word: another record is there too, and the check fails).
record_money() {
  local read
  read=$(remote "find '$dir/red4ext/plugins/tandem' -maxdepth 1 -name 'vrecord-*.txt' -exec sed -n 's/^now money //p' {} +" | tr -d '\r' | tr '\n' ' ' || true)
  read=${read% }
  echo "${read:-none}"
}
# The first gain, then the save.
query money_before money
query cash vitem cash 777
want=$((money_before + 777))
await_value money_in = "$want" 10 money
query sim world sim
run_s=$(remote "$pids_fn"'p=$(game_pids -f "^[A-Z]:.*Cyberpunk2077[.]exe" | head -1); [ -n "$p" ] || exit 1; read -r up _ </proc/uptime; echo $((${up%.*} - $(sed "s/.*) //" "/proc/$p/stat" | cut -d" " -f20) / $(getconf CLK_TCK)))' || true)
behind=$(awk -v r="${run_s:-0}" -v s="$sim" 'BEGIN { printf "%d", r - s }')
note "the game has run ${run_s:-?} s, the new V's world $sim s: $behind s behind"
expect_value "$behind" '>=' 120
mark
cmd save
expect 'save: asked as a guest: character' 10
expect "save: guest: our V is saved \(its record written whole, money $money_in\)" 10
saved=$(record_money)
expect_value "$saved" = "$money_in"
# The gain after it: no save asked, the record's own writes alone.
query cash vitem cash 1111
want=$((money_in + 1111))
await_value money_late = "$want" 10 money
start=$SECONDS written=none
while ((SECONDS - start < 20)); do
  written=$(record_money)
  [ "$written" != "$money_late" ] || break
  sleep 1
done
[ "$written" = "$money_late" ] || fail "the gain after the guest's save is not on disk within 20 s (the record says $written, our V has $money_late): a crash loses it"
echo "  ok: the gain after the save is on disk (in $((SECONDS - start)) s)"
note "the record's writes: $(since | grep -aoE 'v record (text|write)[^;|]*' | tail -2 | tr '\n' ' ' || true)"
reject 'save: guest: our V.s record could not be written'
reject 'v record unwritten'
reject 'watchdog: game thread silent'
# The crash: the record is what is left of this V, whole.
$game stop >/dev/null
pkill -x tandem-peer
after=$(record_money)
expect_value "$after" = "$money_late"
