#!/usr/bin/env bash
# The ride viewer's numbers tell a ride that shakes from one that does not,
# on rides made here whose faults are known. Usage: ride_view.sh PATH/ride-view
set -euo pipefail
view=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# ahead: a copy that ran 20 m on through a loss and waits: smooth, and wrong.
# 12 m/s straight on for 10 s, frames of 33 ms and every fifth of 50.
# smooth: drawn for each frame's own moment, 75 ms behind.
# stamped: the moment taken when the draw was called, 0 to 8 ms off the frame's
#   (the partner's car and people shaking: stamps at the call, not the frame).
ride() {
  awk -v kind="$1" 'BEGIN {
    srand(3)
    print "host_us,moment_us,step_s,x,y,z,qi,qj,qk,qr,vx,vy,vz,true_x,true_y,true_z,put"
    for (i = 0; t < 10; ++i) {
      step = i % 5 ? 0.0333 : 0.05
      t += step
      late = kind == "stamped" ? rand() * 0.008 : 0
      moment = t - 0.075
      printf "%d,%d,%.6f,0,%.6f,0,0,0,0,1,0,12,0,0,%.6f,0,%d\n",
        t * 1e6, moment * 1e6, step, 12 * (moment + late) + (kind == "ahead" ? 20 : 0), 12 * moment, i == 0
    }
  }' >"$work/$1.csv"
}
ride smooth
ride stamped
ride ahead

p95() { sed -n "s/.*$2 mm p50 [0-9.]* p95 \([0-9.]*\).*/\1/p" <<<"$1"; }
check() { # WHAT VALUE TEST
  if awk -v v="$2" "BEGIN { exit !(v $3) }"; then
    echo "ok: $1: $2"
  else
    echo "FAILED: $1: $2, not $3" >&2
    exit 1
  fi
}
smooth=$("$view" "$work/smooth.csv")
stamped=$("$view" "$work/stamped.csv")
check "a smooth ride's judder, mm" "$(p95 "$smooth" judder)" "< 0.5"
check "a ride stamped at the call's judder, mm" "$(p95 "$stamped" judder)" "> 30"
ahead=$("$view" "$work/ahead.csv")
check "a copy 20 m ahead, its judder, mm" "$(p95 "$ahead" judder)" "< 0.5"
check "the same, metres off its car" "$(sed -n 's/^off its car m p50 \([0-9.]*\).*/\1/p' <<<"$ahead")" "== 20"
late=$("$view" "$work/smooth.csv" --camera-late 1 | sed -n 's/.*eye mm p95 \([0-9.]*\).*/\1/p')
check "the cabin against an eye one frame late, mm" "$late" "> 350"

# A picture is drawn: the car's bonnet before the passenger, the sky over it.
"$view" "$work/smooth.csv" --picture "$work/seat.ppm@5" >/dev/null
[ "$(od -An -c -N 11 "$work/seat.ppm" | tr -d ' ')" = 'P6\n1280852' ]
pixel() { od -An -tu1 -j $((16 + 3 * (1280 * $2 + $1))) -N 3 "$work/seat.ppm" | xargs; }
[ "$(pixel 500 470)" = "178 46 52" ] || {
  echo "FAILED: no bonnet before the passenger: $(pixel 500 470)" >&2
  exit 1
}
# Past the ride's end there is no picture, and it says so; a row cut short
# is counted.
if "$view" "$work/smooth.csv" --picture "$work/none.ppm@99" 2>"$work/said"; then exit 1; fi
grep -q "the ride ends at" "$work/said"
{ cat "$work/smooth.csv" && echo "1,2,3"; } >"$work/torn.csv"
"$view" "$work/torn.csv" >"$work/said"
grep -q "^1 row(s) cut short" "$work/said"
# A file that is no ride is refused in words.
echo "a,b" >"$work/none.csv"
if "$view" "$work/none.csv" 2>"$work/said"; then exit 1; fi
grep -q "has no column" "$work/said"
echo "ok"
