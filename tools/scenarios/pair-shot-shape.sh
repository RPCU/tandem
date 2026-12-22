# Two games, the shot's shape measured (multiplayer-leftovers.md row 1): the partner's real gun at our strafing ganger; where each bullet ended on the partner's copy of it and where the same world point falls on our ganger, both in the NPC's own frame; the gap between the two, noted
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# A measurement, no threshold yet: it fails only when no shot pairs. The
# shots: pair-shot-shape.png (ours) and -partner.png, its tracers on the
# ganger. The lines (debug): the shooter's `shot shape: ours at npc N:
# local X Y Z`, ours `shot shape: player P's shot at npc N: local X Y Z`.
# Its gangers fire at the partner, whose hits show as twitches at times.
allow_fallback "hit shown by twitch"
ensure host
partner_join
cmd god on
# The partner too: the ganger's shots downed it 7 s in, before its pilot
# fired once (six hits of 16 %; b32), so nothing paired.
pcmd god on
# The partner 7 m to our side; the ganger 12 m ahead of us, hostile to the
# puppets only: it fights the partner's V and moves while it does.
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
mark
pmark
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger spawned before it is made immortal (its report line comes only every 5 s, later than this)
cmd npc hostile immortal
expect 'npc hostile immortal: [1-9]' 5
# In the open: no cover for it to take. Behind a container 14.7 m off it
# was out of the partner's sight, its shots ended on the cover and none
# paired (02:23 and 07:00 2026-12-06); it still strafes and fires.
cmd npc hostile open
expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
expect "npc hostile: combat target player [0-9]+'s puppet" 30
# A gun in the partner's V's hands, the one the pilot's `equip weapon` draws
# again (the last used): its save's last was its fists, fifteen punches 14 m
# from the ganger and no shot to pair (2026-12-06).
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
# The partner's pad and view: its real weapon, at the ganger's copy.
mkdir -p "$out"
pgame pilot run tools/pilot/routines/shoot-hostile.pilot >"$out/pilot-partner.log" 2>&1 || note "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner.log" | tail -2 | tr '\n' ' ')"
shot pair-shot-shape
pshot=$(pgame shot pair-shot-shape-partner) || fail "no screenshot of the partner"
cp "$pshot" "$out/"
pause 2 # settle: the last shots' lines come in (ours drawn up to 1.5 s after the partner's shot, the pairing's window)
since | grep -F 'shot shape: player ' >"$out/shape-ours.txt" || true
psince | grep -F 'shot shape: ours at npc ' >"$out/shape-partner.txt" || true
summary=$(
  python3 - "$out/shape-partner.txt" "$out/shape-ours.txt" <<'PY'
import re, sys, math, datetime
def read(path, pat):
    out = []
    for line in open(path, errors="replace"):
        m = re.search(r"^\[(\d+-\d+-\d+ [\d:.]+)\].*" + pat + r"npc (\d+): local (\S+) (\S+) (\S+)", line)
        if m:
            t = datetime.datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f").timestamp()
            out.append((t, int(m.group(2)), tuple(float(v) for v in m.group(3, 4, 5))))
    return out
shooter = read(sys.argv[1], r"shot shape: ours at ")
drawn = read(sys.argv[2], r"shot shape: player \d+'s shot at ")
used, gaps = set(), []
for t, npc, p in drawn:
    best = None
    for i, (ts, n, q) in enumerate(shooter):
        if i in used or n != npc or not (-0.2 <= t - ts <= 1.5):
            continue
        if best is None or ts > shooter[best][0]:
            best = i
    if best is not None:
        used.add(best)
        gaps.append(math.dist(p, shooter[best][2]))
if gaps:
    print(f"{len(gaps)} pairs of {len(drawn)} drawn and {len(shooter)} fired: gap mean {sum(gaps)/len(gaps):.3f} m, max {max(gaps):.3f} m, under 0.1 m {sum(g < 0.1 for g in gaps)}")
else:
    print(f"0 pairs of {len(drawn)} drawn and {len(shooter)} fired")
PY
)
note "shot shape: $summary"
echo "$summary" >"$out/shape-summary.txt"
# Out of the partner's sight all the same (it strafed behind something):
# the partner's shots end on that, drawn here on no NPC, and its own aim
# to miss (no line of sight).
case $summary in 0\ pairs*)
  since | has -E "npc [0-9]+'s shots at player [0-9]+ aimed to miss by no line of sight" &&
    fail "no shot of the partner paired: the ganger was out of its sight ($summary)"
  fail "no shot of the partner paired with its drawing here ($summary)"
  ;;
esac
cmd npc hostile clear
pcmd revive fresh
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
