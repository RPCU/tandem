#!/usr/bin/env bash
echo "=== $1"
build/linux/tests/tandem-tests --test-case="a join over a line*,a peer that stands still*,a friend whose link*,a guest that is heard*,a join answered later*" | grep -aE "joins at|words:|bytes on the wire|ERROR|values|test cases"
[ "$1" = nobrake ] && exit 0
peer=$PWD/build/linux/peer/tandem-peer; d=$(mktemp -d)
for i in 1 2 3 4; do "$peer" sim-fuzz --players 4 --seeds 500 --first $((i * 10000)) --seconds 12 --pace 4 --keep-failed $d/k$i 2>&1 | grep -aE "sim: joining as|sim: in the session|sim-fuzz" >$d/w$i.log & done; wait
cat $d/w?.log >$d/all; python3 .github/joins.py "$1" $d/all
grep -ah 'sim-fuzz:   [^k]' $d/all | sed -E 's/^\[ *[0-9.]+\] //; s/player [0-9]/player N/g; s/npc [0-9]+/npc N/g' | cut -c1-110 | sort | uniq -c | sort -rn | head
grep -aoE "busiest link up [0-9]+ down [0-9]+" $d/all | awk '{u+=$4; d+=$6; if($4>mu)mu=$4; if($6>md)md=$6; n++} END{print "busiest 5 s of a link, mean up " u/n " down " d/n ", most up " mu " down " md " kbit/s"}'
[ "$1" = now ] && { cd build/linux/tests; timeout 600 ./tandem-tests >$d/suite.log 2>&1; grep -aE "ERROR|^\[doctest\] test cases" $d/suite.log | head -20; }
exit 0
