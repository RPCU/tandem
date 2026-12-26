# Two games: the partner comes from far off to where our V stands among cars no game takes away (Judy's van, the gangs' cars at the test field): each is one car on its screen, no second one in its place
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Not run in game yet. Its game spawns a copy of each of our parked cars as
# the two are linked (150 m), its own streaming in only as its V comes near:
# before the fix both stood there (Traffic.reds TakesOver; traffic.md).
# Decided by what happened: a car twice is the fault, a copy of ours whose
# place its own took ("streamed in: its body now") is the fix at work, and
# neither says nothing (its own came first, or the field held none).
# To look at: the parked cars round the two Vs, each once (parked-late).
where=${WHERE:-test-field}
ensure host
at "$where"
partner_join
read -r hx hy hz hyaw <<<"$(spot "$where")"
# cars LOG: "KIND RECORD X Y Z" for each car with a body in its last list.
cars() {
  awk '/street list: our V at / { n = 0 } /street list: ([0-9]+ (ours|proxy)|own) / && !/ no body / {
    for (i = 1; i < NF && $i != "list:"; i++);
    alone = $(i + 1) == "own"; kind = alone ? "own" : $(i + 2); record = alone ? $(i + 2) : $(i + 3)
    for (; i < NF && $i != "at"; i++);
    row[++n] = kind " " record " " $(i + 1) " " $(i + 2) " " $(i + 3) }
    END { for (i = 1; i <= n; i++) print row[i] }' <<<"$1"
}
# twice CARS: each pair of one record within 2.5 m: one car twice.
twice() {
  awk '{ k[NR] = $1; r[NR] = $2; x[NR] = $3; y[NR] = $4; z[NR] = $5 }
    END { for (i = 1; i <= NR; i++) for (j = i + 1; j <= NR; j++) { d = sqrt((x[i] - x[j]) ^ 2 + (y[i] - y[j]) ^ 2 + (z[i] - z[j]) ^ 2)
      if (r[i] == r[j] && d < 2.5) printf "%s and %s %s at %.0f %.0f\n", k[i], k[j], r[i], x[i], y[i] } }' <<<"$1" | sort -u
}
# The partner out past its own cars' streaming (some 130 m) and unlinked
# (190 m), then back beside our V.
pat "${AWAY:-kabuki-market}"
pause 6 # settle: its world there, the two unlinked
mark
cmd street list
expect 'street list: [0-9]+ vehicle\(s\)' 10
synced
parked=$(cars "$(since)" | awk -v x="$hx" -v y="$hy" '$1 != "proxy" && ($3 - x) ^ 2 + ($4 - y) ^ 2 < 3600' | grep -c . || true)
note "$parked car(s) of our world within 60 m of $where"
happened "$parked" 'parked cars of our world where the partner comes back'
# First to where the two are linked (150 m) and its own cars not yet
# streamed in: our copies stand there before its own come (2026-12-24: its
# own came first, nothing to judge).
if [ "${APPROACH:-kabuki-market}" != none ]; then
  for way in ${APPROACH_WAYS:-"135 0" "0 135" "0 -135" "-135 0"}; do
    read -r ax ay <<<"$way"
    from=$(psettled_lines)
    pcmd teleport "$(awk -v x="$hx" -v y="$hy" -v a="$ax" -v b="$ay" 'BEGIN { print x + a, y + b }') $hz $hyaw"
    from=$(settled_before partner "$from")
    await_settled partner "$from" "$(awk -v x="$hx" -v a="$ax" 'BEGIN { print x + a }')" "$(awk -v y="$hy" -v b="$ay" 'BEGIN { print y + b }')" "$hz" 30 first >/dev/null && break
    note "no ground $way m off: another side"
  done
  pause 4 # settle: our cars' copies spawn there (no line says all have)
fi
pmark
# (Not waited for: the lists are of its arrival too.)
pcmd teleport "$(awk -v x="$hx" 'BEGIN { print x + 3 }') $hy $hz $hyaw"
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
pquery there position
awk -v t="$there" -v x="$hx" -v y="$hy" 'BEGIN { split(t, p, " "); exit !((p[1] - x) ^ 2 + (p[2] - y) ^ 2 < 100) }' ||
  fail "the partner's V did not come back to $where: it is at $there"
doubles=''
for sample in 1 2; do
  from=$(psince | grep -cE 'street list: [0-9]+ vehicle\(s\)' || true)
  pcmd street list
  start=$SECONDS
  while psynced && [ "$(psince | grep -cE 'street list: [0-9]+ vehicle\(s\)' || true)" -le "$from" ]; do
    ((SECONDS - start < 10)) || fail "no car list from the partner's game within 10 s"
    sleep 0.3
  done
  here=$(cars "$(psince)")
  now=$(twice "$here")
  # One on its way out in the first list is no double.
  if [ "$sample" = 1 ]; then doubles=$now; else doubles=$(comm -12 <(echo "$doubles") <(echo "$now") | sed '/^$/d'); fi
  pause 3 # settle: between the two lists
done
pshot parked-late || true
shot parked-late-host
taken=$(psince | grep -c 'our own copy of it streamed in: its body now' || true)
note "$(grep -c . <<<"$here" || true) car(s) on the partner's screen, $taken copy(ies) gave their place to its own"
[ -z "$doubles" ] || {
  staged
  fail "one parked car twice on the partner's screen: $(tr '\n' ';' <<<"$doubles")"
}
[ "$taken" -gt 0 ] || fail "not decided: no copy of ours stood there before the partner's own car streamed in"
staged
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
