#!/usr/bin/env python3
"""How long the host's Welcome takes, by the guest's link: welcome.py LOG..."""
import collections, re, sys
late = collections.defaultdict(list)
for path in sys.argv[1:]:
    link, sent = {}, {}
    for line in open(path, errors="replace"):
        if "sim-fuzz: seed" in line:
            link, sent = {}, {}
        m = re.search(r"\[\s*([0-9.]+)\] (host|guest \d+)(?: \(?\w*\)?)?: (.*)", line)
        if not m:
            continue
        at, who, what = float(m[1]), m[2], m[3]
        if j := re.search(r"sim: joining as .*", what):
            b = re.search(r"a bad link: (\d+ ms, \d+% lost)", what)
            link[who] = b[1] if b else "clean"
        elif w := re.match(r"wire to (\d+) Welcome you (\d+)", what):
            sent[w[2]] = at
        elif (w := re.match(r"wire from 0 Welcome you (\d+)", what)) and w[1] in sent:
            late[link.get(who, "?")].append((at - sent.pop(w[1])) % 100)
for name, all_ in sorted(late.items()):
    all_.sort(); n = len(all_)
    print(f"{name:20} {n:6} joins: median {all_[n // 2]:.2f} s, 99% {all_[n * 99 // 100]:.2f}, 99.9% {all_[n * 999 // 1000]:.2f}, longest {all_[-1]:.2f}; over 1 s {sum(a > 1 for a in all_)}, 2 s {sum(a > 2 for a in all_)}, 3 s {sum(a > 3 for a in all_)}")
