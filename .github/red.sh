#!/usr/bin/env bash
echo "=== $1"
for i in 1 2; do build/linux/tests/tandem-tests --test-case="a join over a line*" | grep -aE "MESSAGE|joins at|ERROR|test cases"; done
peer=$PWD/build/linux/peer/tandem-peer; d=$(mktemp -d)
for i in 1 2 3 4; do "$peer" sim-fuzz --players 4 --seeds 500 --first $((i * 10000)) --seconds 12 --pace 4 --keep-failed $d/k$i >$d/w$i.log 2>&1 & done; wait
python3 .github/welcome.py $d/w*.log
grep -ah 'sim-fuzz:   ' $d/w*.log | sed -E 's/^\[ *[0-9.]+\] //; s/player [0-9]/player N/g; s/npc [0-9]+/npc N/g' | cut -c1-110 | sort | uniq -c | sort -rn | head
[ "$1" = now ] && { cd build/linux/tests; timeout 600 ./tandem-tests >$d/all.log 2>&1; grep -aE "ERROR|^\[doctest\] test cases" $d/all.log | head -20; }
exit 0
