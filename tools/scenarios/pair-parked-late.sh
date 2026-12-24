# Two games: the partner comes from 140 m off to where our V stands among cars no game takes away (Judy's van, the gangs' cars at the test field): each is one car on its screen, no second one in its place
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Not run in game yet. Its game spawns a copy of each of our parked cars as
# the two are linked, its own streaming in only as its V comes near: before
# the fix both stood there (Traffic.reds TakesOver; traffic.md).
ensure host
at "${WHERE:-test-field}"
partner_join
read -r hx hy hz hyaw <<<"$(spot "${WHERE:-test-field}")"
# The partner out past its own cars' streaming (some 130 m), linked still
# (150 m), then back beside our V.
pmark
away=$(awk -v x="$hx" 'BEGIN { printf "%.1f", x + 400 }')
pcmd teleport "$away $hy $hz $hyaw"
pause 6 # settle: its world there, the two unlinked
near=$(awk -v x="$hx" 'BEGIN { printf "%.1f", x + 3 }')
pcmd teleport "$near $hy $hz $hyaw"
# How long each parked car has no body on its screen meanwhile (a car of its
# own on its way out, taken as that car's body, left it with none until the
# next check: parked-leaves, 2026-12-24): a list every second or so.
for _ in $(seq 14); do
  pcmd street list
  pause 1
done
psynced
bare=$(
  python3 - <(psince) <<'PY'
import datetime, re, sys
stamp = re.compile(r"\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]")
since, longest = {}, {}
listed, at = {}, None
for line in open(sys.argv[1], errors="replace"):
    if m := stamp.search(line):
        now = datetime.datetime.strptime(m[1], "%Y-%m-%d %H:%M:%S.%f").timestamp()
    if "street list: our V at" in line:
        listed, at = {}, now
    elif at and (m := re.search(r"street list: (\d+) (?:ours|proxy) (\S+) (no body)?", line)):
        listed[m[1]] = (m[2], bool(m[3]))
    elif at and re.search(r"street list: \d+ vehicle\(s\)", line):
        for car, (record, none) in listed.items():
            if none:
                first = since.setdefault(car, at)
                longest[car] = max(longest.get(car, (0, record))[0], at - first), record
            else:
                since.pop(car, None)
        at = None
for car, (seconds, record) in sorted(longest.items(), key=lambda e: -e[1][0]):
    print(f"{seconds:.1f} s {car} {record}")
PY
)
note "cars without a body on the partner's screen, the longest first: $(head -5 <<<"$bare" | tr '\n' ';') ($(grep -c . <<<"$bare" || true) in all)"
pmark
pcmd street list
expect_partner 'street list: [0-9]+ vehicle\(s\)' 10
lists=$(psince | grep -aE 'street list: ([0-9]+ (ours|proxy)|own) ')
note "$(grep -c 'our own copy of it streamed in' < <(psince) || true) copies taken as bodies since the last list"
# A car of one record within 2.5 m of another of it: one car twice.
twice=$(
  python3 - "$lists" <<'PY'
import math, re, sys
cars = []
for line in sys.argv[1].splitlines():
    m = re.search(r"street list: (\d+ (?:ours|proxy)|own) (\S+) .*?\bat (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)", line)
    if m and " no body " not in line:
        cars.append((m[1], m[2], tuple(float(v) for v in m.groups()[2:])))
for i, a in enumerate(cars):
    for b in cars[i + 1:]:
        if a[1] == b[1] and math.dist(a[2], b[2]) < 2.5:
            print(f"{a[0]} and {b[0]} {a[1]} {math.dist(a[2], b[2]):.1f} m apart")
PY
)
pshot parked-late || true
shot parked-late-host
[ -z "$twice" ] || fail "one parked car twice on the partner's screen: $twice"
[ -n "$lists" ] || fail "no car listed near the partner's V"
