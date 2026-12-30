#!/usr/bin/env bash
# A sweep of in-game scenarios (tools/scenario.sh, one at a time), ordered
# for few restarts, each failure classed for triage.
#
#   tools/sweep.sh [OPTIONS] [NAME...]   these scenarios (default: all but
#                                        the by-hand ones and, without
#                                        PILOT=1, the pilot's, without
#                                        TANDEM_PARTNER, the two games' ones)
#   tools/sweep.sh --rerun-failed FILE   the failures of an earlier results file
#   tools/sweep.sh regression            every scenario marked "# regression"
#                                        (docs/architecture/coverage.md): the
#                                        mock ones on TANDEM_INSTANCE (a) and
#                                        TANDEM_PARTNER (c) side by side, then
#                                        the two games' ones on both; those
#                                        whose inputs did not change since
#                                        their last pass are skipped, and
#                                        those a golden pass proves
#                                        (replay-proven, below)
#   tools/sweep.sh --list [NAME...]      the order, with each one's group
#
#   --no-skip      regression: run those that passed on the same inputs too
#                  (also when the last full run is SWEEP_FULL_DAYS old, 7)
#   --out DIR      results.txt and each scenario's output (NAME.log) there
#                  (default .cache/sweeps/YYYYMMDD-HHMMSS)
#   --timeout S    one scenario's limit (default 900, SWEEP_TIMEOUT)
#   --by-hand      keep the by-hand ones ("# by hand", or an expect of 120 s
#                  and more in a file that says "by hand" or "waits for")
#   --instances N  N games at once: the Steam game (instance 0) and the first
#                  N-1 instances of tools/instance.sh named in SWEEP_INSTANCES
#                  (default "a b c"), each a slice of the list (whole groups
#                  where it can), in parallel; results.txt merged in the
#                  sweep's order, with a 7th column, the game. Those that
#                  need the Steam game (needs_main, below) stay on it.
#                  regression: 2 (ours and the partner) unless 1 is given
#   --risk         the order that finds failures soonest instead of the one
#                  below: two games first, then by past failures per minute,
#                  still grouped by role; those that never fail come last
#                  (tools/sweep-order.py, from every worktree's results)
#   --weights FILE a results.txt whose seconds balance the slices (default:
#                  one per scenario)
#
# Order: (SWEEP_RUNNING_FIRST=1: the role and keys the game already runs as
# first, no start for them when the build is the same,) the two games' ones
# ("# needs two games") after the others, then
# grouped by the scenario's ensure line (role and tandem.ini keys: one
# restart per group), in a group those that stop the game at their end
# last, "# runs last" ones after every group.
# Passes: every PASS is noted in TANDEM_PASSES (default
# ~/.cache/tandem/passes.txt, every worktree's) with the fingerprint of
# what it proves in game (tools/scenario-inputs.py: its own files, the
# harness parts it runs, the shared build, the game files its checks and
# commands reach, committed or not) and core's; the regression group skips
# a scenario whose last pass has today's fingerprint and today's core, or
# another core when CI passed on this commit (gh) and core has no change
# not committed. An "@full" line notes each regression run that skipped
# nothing; with none in SWEEP_FULL_DAYS (7) days, it skips nothing.
# Replay-proven (tools/golden.py proven; docs/architecture/testing.md,
# "Replay-proven"): one whose last golden pass (TANDEM_GOLDEN=1) replays
# clean on this tree, its only changed inputs being core or scripts the VM
# re-runs, is skipped too and listed in replay-proven.txt (SWEEP_REPLAY=0:
# not asked).
# After a failure, a game that crashed (REDGraph's "[crash] thread" in the
# newest red4ext/logs/redgraph-*.log, or CrashReporter.exe) or hangs (the
# newest tandem log does not grow for 20 s after a `coop status` while the
# game process lives): every thread's backtrace first (tools/game.sh bt, into
# the evidence folder), then tools/game.sh stop (the next ensure starts it).
# results.txt: one line per scenario, tab-separated: name, PASS|FAIL,
# seconds, class, the first FAIL line (a pass: what happened in it), the
# evidence folder. The end prints
# the failures grouped by class (docs/architecture/testing.md, "Sweeps").
# Never run this while someone plays (AGENTS.md). Several games at once:
# docs/architecture/two-instances.md, "Sweeps on two games" (instances a
# and b side by side, 2026-11-29).
# shellcheck disable=SC2029,SC2030,SC2031 # (each slice's exports are its own)
set -euo pipefail
cd "$(dirname "$0")/.."

host=${GAME_HOST:-anya}
game=tools/game.sh
scenario=tools/scenario.sh
# One connection for every call, as tools/game.sh's (TANDEM_SSH_MUX=0: off).
ssh_mux=()
if [ "${TANDEM_SSH_MUX:-1}" != 0 ] && mkdir -p "$HOME/.cache/tandem"; then
  ssh_mux=(-o ControlMaster=auto -o "ControlPath=$HOME/.cache/tandem/ssh-%C" -o ControlPersist=300)
fi
remote() { ssh "${ssh_mux[@]}" "$host" "$@"; }
# This shell's game, from tools/game.sh where (sweep_slice).
instance='' dir='' cache='' pids_fn=''

out='' limit=${SWEEP_TIMEOUT:-900} by_hand='' list='' rerun='' names=() instances='' weights=''
regression='' no_skip='' full='' risk=''
passes=${TANDEM_PASSES:-$HOME/.cache/tandem/passes.txt}
while [ $# -gt 0 ]; do
  case $1 in
  regression) regression=1 ;;
  --no-skip) no_skip=1 ;;
  --out) out=${2:?--out DIR} && shift ;;
  --timeout) limit=${2:?--timeout SECONDS} && shift ;;
  --by-hand) by_hand=1 ;;
  --list) list=1 ;;
  --risk) risk=1 ;;
  --rerun-failed) rerun=${2:?--rerun-failed FILE} && shift ;;
  --instances) instances=${2:?--instances N} && shift ;;
  --weights) weights=${2:?--weights FILE} && shift ;;
  -h | --help)
    sed -n '2,63p' "$0"
    exit 0
    ;;
  -*)
    echo "sweep: unknown option $1" >&2
    exit 2
    ;;
  *) names+=("$1") ;;
  esac
  shift
done

file_of() { echo "tools/scenarios/$1.sh"; }

# A person in game must do something: an explicit "# by hand", or a long
# wait (an expect of 120 s or more) with words for a person.
is_by_hand() {
  local f
  f=$(file_of "$1")
  grep -q '^# by hand' "$f" && return 0
  grep -qE '^ *expect(_peer)? .* (1[2-9][0-9]|[2-9][0-9]{2}|[0-9]{4,})$' "$f" && grep -qE 'by hand|waits for' "$f"
}

# Only the Steam game (instance 0) runs it, beside other games: "# needs the
# main game"; the by-hand ones (a person watches that game's screen); the
# pilot's (its pad and keys are the Steam game's); keys (tools/game.sh key,
# hold: codes chosen on anya's AZERTY session, an instance's own X keymap
# is another); the port 27450 named anywhere but a mock player's address
# (a log line it expects, a coop join, ss): an instance has its own port.
needs_main() {
  local f
  f=$(file_of "$1")
  grep -qE '^# needs the (main game|pilot)' "$f" && return 0
  is_by_hand "$1" && return 0
  # shellcheck disable=SC2016 # (a scenario's own words)
  grep -qE '(\$game|tools/game\.sh) (key|hold)( |$)' "$f" && return 0
  grep -q 27450 < <(grep -vE '^ *(#|peer |peer2 )' "$f")
}

# NAME... in sweep order: "NAME<TAB>GROUP" lines.
order() {
  local name f last pair stops group save
  for name in "$@"; do
    f=$(file_of "$name")
    last=0 pair=0 stops=0
    grep -q '^# runs last' "$f" && last=1
    # The partner game starts with the first of these: once the others ran.
    grep -q '^# needs two games' "$f" && pair=1
    # shellcheck disable=SC2016 # (a scenario's own words)
    grep -qE '^[^#]*\$game stop' "$f" && stops=1
    # One that spends its game (restarted after it) as one that stops it.
    grep -q '^# spends the game' "$f" && stops=1
    # One run without Load Begone (tools/scenario.sh, run): together too.
    grep -qE '^ *(menu_up|loaded|new_game)( |$)' "$f" && stops=1
    group=$(sed -n 's/^ensure //p' "$f" | head -1)
    # (The saves it starts from, "# save:": those of a group together, so
    # that each is loaded once.)
    save=''
    [ "${TANDEM_USE_SAVES:-0}" != 1 ] || save=$(sed -nE 's/^# (partner )?save: ([a-z0-9-]+).*/\1\2/p' "$f" | tr '\n' ' ')
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$last" "$pair" "${group:--}" "$stops" "$save" "$name"
  done | LC_ALL=C sort -t$'\t' -k1,1n -k2,2n -k3,3 -k4,4n -k5,5 -k6,6 |
    awk -F'\t' '{ print $6 "\t" ($1 == 1 ? "last, " : "") ($2 == 1 ? "two games, " : "") $3 }'
}

# The fingerprint of what a scenario proves in game (the header's
# "Passes"), tools/scenario-inputs.py's, for the names this run may note
# or skip; and core's. (As the sweep starts: what it runs on, not what the
# tree became since.)
declare -A prints=()
load_prints() {
  local n p
  while IFS=$'\t' read -r n p; do prints[$n]=$p; done < <(python3 tools/scenario-inputs.py "$@")
  core_print=$(python3 tools/scenario-inputs.py --core)
}
core_print=''
fingerprint() { echo "${prints[$1]:?no fingerprint for $1}"; }

# Core's logic is proven offline (its doctests, the referee, the simulated
# games): CI passed on this commit and core has no change not committed.
# Asked once (gh), only when a pass ran on another core.
core_proven=''
core_is_proven() {
  if [ -z "$core_proven" ]; then
    core_proven=no
    if [ -z "$(git status --porcelain -- core)" ] &&
      [ "$(gh run list --commit "$(git rev-parse HEAD)" --workflow ci.yaml --json conclusion --jq '.[0].conclusion' 2>/dev/null)" = success ]; then
      core_proven=yes
    fi
    echo "== core's change since a pass: $([ "$core_proven" = yes ] && echo 'proven by CI on this commit' || echo 'not proven by CI on this commit (or not committed): it re-runs them')"
  fi
  [ "$core_proven" = yes ]
}

# NAME passed on these inputs before (its last line in the passes file),
# and on this core or one CI proved.
passed_here() {
  [ -f "$passes" ] || return 1
  local fp core
  read -r fp core < <(awk -F'\t' -v n="$1" '$1 == n { p = $2; c = $5 } END { print p, c }' "$passes")
  [ "$fp" = "$(fingerprint "$1")" ] || return 1
  [ "$core" = "$core_print" ] || core_is_proven
}

# The last full regression run (a line "@full<TAB>-<TAB>DATE"): none within
# SWEEP_FULL_DAYS days, this one skips nothing.
full_due() {
  local last
  last=$(awk -F'\t' '$1 == "@full" { d = $3 } END { print d }' "$passes" 2>/dev/null || true)
  [ -n "$last" ] || return 0
  [ "$(date -d "$last + ${SWEEP_FULL_DAYS:-7} days" +%s)" -le "$(date +%s)" ]
}

if [ -n "$rerun" ]; then
  [ -f "$rerun" ] || {
    echo "sweep: no results file $rerun" >&2
    exit 2
  }
  mapfile -t names < <(awk -F'\t' '$2 == "FAIL" { print $1 }' "$rerun")
  [ ${#names[@]} -gt 0 ] || {
    echo "sweep: no failure in $rerun"
    exit 0
  }
elif [ -n "$regression" ]; then
  [ ${#names[@]} -eq 0 ] || {
    echo "sweep: regression takes no names" >&2
    exit 2
  }
  # Two games at most: ours and the partner, the mock ones split between
  # them side by side, then the pairs on both (docs/architecture/coverage.md,
  # "The regression set"); --instances 1: all on ours, the pairs last.
  instances=${instances:-2}
  [ "$instances" = 1 ] || [ "$instances" = 2 ] || {
    echo "sweep: regression runs on one game or two (ours and the partner), not --instances $instances" >&2
    exit 2
  }
  ours=${TANDEM_INSTANCE:-a} partner=${TANDEM_PARTNER:-c}
  [ "$ours" != "$partner" ] || {
    echo "sweep: TANDEM_INSTANCE and TANDEM_PARTNER name one game ($ours)" >&2
    exit 2
  }
  export TANDEM_PARTNER=$partner
  SWEEP_INSTANCES="$ours $partner"
  full=''
  if [ -z "$no_skip" ] && [ -z "$list" ] && full_due; then
    no_skip=1 full=1
    echo "== regression: no full run in ${SWEEP_FULL_DAYS:-7} days: this one skips nothing"
  fi
  [ -z "$no_skip" ] || full=1
  regression_names=()
  for f in tools/scenarios/*.sh; do
    grep -q '^# regression' "$f" && regression_names+=("$(basename "$f" .sh)")
  done
  [ -n "$list" ] || load_prints "${regression_names[@]}"
  skipped=0 candidates=()
  for name in "${regression_names[@]}"; do
    if [ -z "$no_skip" ] && [ -z "$list" ] && passed_here "$name"; then
      skipped=$((skipped + 1))
      continue
    fi
    candidates+=("$name")
  done
  # Those a golden pass proves on this tree (asked once, for all of them).
  declare -A replay_proven=()
  if [ -z "$no_skip" ] && [ -z "$list" ] && [ "${SWEEP_REPLAY:-1}" != 0 ] && [ ${#candidates[@]} -gt 0 ]; then
    while IFS=$'\t' read -r n verdict why; do
      [ "$verdict" = yes ] && replay_proven[$n]=$why
    done < <(python3 tools/golden.py proven "${candidates[@]}" 2>/dev/null || true)
  fi
  for name in "${candidates[@]}"; do
    if [ -n "${replay_proven[$name]:-}" ]; then
      echo "== $name: replay-proven (${replay_proven[$name]})"
      continue
    fi
    names+=("$name")
  done
  echo "== regression: ${#names[@]} scenarios, $skipped skipped (passed on these inputs: tools/scenario-inputs.py --why NAME; --no-skip runs them), ${#replay_proven[@]} replay-proven (tools/golden.py proven NAME)"
  [ ${#names[@]} -gt 0 ] || exit 0
elif [ ${#names[@]} -eq 0 ]; then
  for f in tools/scenarios/*.sh; do
    name=$(basename "$f" .sh)
    if [ -z "${PILOT:-}" ] && grep -q '^# needs the pilot' "$f"; then continue; fi
    # Two real games: only with the partner named (tools/scenario.sh).
    if [ -z "${TANDEM_PARTNER:-}" ] && grep -q '^# needs two games' "$f"; then continue; fi
    if [ -z "$by_hand" ] && is_by_hand "$name"; then continue; fi
    names+=("$name")
  done
fi
for name in "${names[@]}"; do
  [ -f "$(file_of "$name")" ] || {
    echo "sweep: no scenario $name" >&2
    exit 2
  }
done
[ -n "$regression" ] || [ -n "$list" ] || load_prints "${names[@]}"
# The recordings these replay, looked at before a game is taken: one this build
# cannot read is made anew first, by the scenario that records it, on the first
# game and alone (tools/recordings.py). One made by hand, or by a scenario that
# needs what is not here, is said: those that replay it fail at once, by its name.
# (Said on stderr: --list is read by programs.)
recorders=()
{
  python3 tools/recordings.py "${names[@]}" | sed 's/^/== /' || true
  while read -r name; do
    if is_by_hand "$name" || { [ -z "${PILOT:-}" ] && grep -q '^# needs the pilot' "$(file_of "$name")"; }; then
      echo "== $name is not run by itself: by hand, or PILOT=1"
      continue
    fi
    recorders+=("$name")
  done < <(python3 tools/recordings.py --makers "${names[@]}" 2>/dev/null || true)
} >&2
if [ ${#recorders[@]} -gt 0 ]; then
  mapfile -t names < <(printf '%s\n' "${names[@]}" | grep -vxF -f <(printf '%s\n' "${recorders[@]}"))
  [ -n "$list" ] || load_prints "${recorders[@]}"
  mapfile -t recorders < <(order "${recorders[@]}")
fi
instances=${instances:-1}
mapfile -t ordered < <(order "${names[@]}" | if [ -n "$risk" ]; then python3 tools/sweep-order.py ${list:+--why}; else cat; fi)
[ ${#ordered[@]} = "${#names[@]}" ] || {
  echo "sweep: ${#ordered[@]} of ${#names[@]} scenarios in the order" >&2
  exit 2
}
# Regression on two games: the mock ones in slices side by side, the pairs
# after them, on both.
pairs=()
if [ -n "$regression" ] && [ "$instances" = 2 ]; then
  mapfile -t pairs < <(printf '%s\n' "${ordered[@]}" | awk -F'\t' '$2 ~ /two games, /')
  mapfile -t ordered < <(printf '%s\n' "${ordered[@]}" | awk -F'\t' '$2 !~ /two games, /')
fi

# The games: SWEEP_INSTANCES' first N (instances: the Steam game is the
# player's; TANDEM_STEAM_GAME=1 puts it first, as it was; never for the
# regression set).
[[ $instances =~ ^[1-9][0-9]?$ ]] || {
  echo "sweep: --instances N, 1 to 99" >&2
  exit 2
}
read -r -a spare <<<"${SWEEP_INSTANCES:-a b c}"
if [ "${TANDEM_STEAM_GAME:-}" = 1 ] && [ -z "$regression" ]; then
  games=(main "${spare[@]:0:instances-1}")
else
  games=("${spare[@]:0:instances}")
fi
[ ${#games[@]} = "$instances" ] || {
  echo "sweep: --instances $instances needs that many names in SWEEP_INSTANCES (${SWEEP_INSTANCES:-a b c})" >&2
  exit 2
}
[ -z "$weights" ] || [ -f "$weights" ] || {
  echo "sweep: no results file $weights" >&2
  exit 2
}

# The ordered list in N slices, "NAME<TAB>GROUP<TAB>SLICE" lines, each
# slice in the sweep's order: those that need the Steam game on slice 0; the
# others in runs of one group (cut where a run is more than a slice's
# share: one more game start), the heaviest first, each to a slice that has
# its group already and room, else to the lightest. Weights: the seconds of
# --weights (the mean for a scenario not in it), else one each.
slices() {
  local entry
  for entry in "${ordered[@]}"; do
    if [ "$instances" -gt 1 ] && needs_main "${entry%%$'\t'*}"; then
      printf '%s\t1\n' "$entry"
    else
      printf '%s\t0\n' "$entry"
    fi
  done | awk -F'\t' -v n="$instances" -v weights="$weights" '
    BEGIN {
      if (weights != "")
        while ((getline line < weights) > 0) {
          split(line, f, "\t")
          if (f[3] ~ /^[0-9]+$/) { secs[f[1]] = f[3]; sum += f[3]; known++ }
        }
      mean = known ? sum / known : 1
    }
    {
      name[NR] = $1; grp[NR] = $2; w[NR] = ($1 in secs) ? secs[$1] : mean; total += w[NR]
      if ($3 == 1) { at[NR] = 0; load[0] += w[NR]; has[0, $2] = 1 }
    }
    END {
      share = total / n
      for (i = 1; i <= NR; i++) {
        if (i in at) continue
        if (!p || grp[i] != pgrp[p] || (size[p] > 0 && size[p] + w[i] > share)) { p++; pgrp[p] = grp[i] }
        member[p, ++count[p]] = i; size[p] += w[i]
      }
      for (c = 1; c <= p; c++) {
        best = 0
        for (k = 1; k <= p; k++) if (!placed[k] && (!best || size[k] > size[best])) best = k
        placed[best] = 1
        s = -1
        for (t = 0; t < n; t++)
          if (has[t, pgrp[best]] && load[t] + size[best] <= share && (s < 0 || load[t] < load[s])) s = t
        if (s < 0) { s = 0; for (t = 1; t < n; t++) if (load[t] < load[s]) s = t }
        load[s] += size[best]; has[s, pgrp[best]] = 1
        for (j = 1; j <= count[best]; j++) at[member[best, j]] = s
      }
      for (i = 1; i <= NR; i++) printf "%s\t%s\t%d\n", name[i], grp[i], at[i]
    }'
}
mapfile -t sliced < <(slices)

if [ -n "$list" ]; then
  if [ "$instances" = 1 ]; then
    [ ${#recorders[@]} = 0 ] || printf '%s\n' "${recorders[@]}" | awk -F'\t' '{ printf "%-28s %s\n", $1, $2 }'
    printf '%s\n' "${ordered[@]}" | awk -F'\t' '{ printf "%-28s %s\n", $1, $2 }'
  else
    [ ${#recorders[@]} = 0 ] || printf '%s\n' "${recorders[@]}" | awk -F'\t' -v g="${games[0]}" '{ printf "%-28s %-6s %s\n", $1, g, $2 }'
    printf '%s\n' "${sliced[@]}" | awk -F'\t' -v games="${games[*]}" 'BEGIN { ng = split(games, g, " ") }
      { printf "%-28s %-6s %s\n", $1, g[$3 + 1], $2; n[$3]++ }
      END { for (s = 0; s < ng; s++) printf "== %s: %d scenarios\n", g[s + 1], n[s] }'
    [ ${#pairs[@]} = 0 ] || {
      printf '%s\n' "${pairs[@]}" | awk -F'\t' -v g="${games[0]}+${games[1]}" '{ printf "%-28s %-6s %s\n", $1, g, $2 }'
      echo "== then on both: ${#pairs[@]} scenarios"
    }
  fi
  exit 0
fi

out=${out:-.cache/sweeps/$(date +%Y%m%d-%H%M%S)}
mkdir -p "$out"
results=$out/results.txt
if [ -n "$regression" ] && [ ${#replay_proven[@]} -gt 0 ]; then
  for name in "${!replay_proven[@]}"; do printf '%s\t%s\n' "$name" "${replay_proven[$name]}"; done | sort >"$out/replay-proven.txt"
fi
: >"$results"

# After a failure: "crash LINE", "hang", "ok" or "down" (no game).
# The hang check asks `coop status` (a line in a game that runs) and waits
# up to 20 s for the log to grow.
# (This game's processes only: game_pids, tools/game.sh's.)
health() {
  {
    echo "$pids_fn"
    cat
  } <<'REMOTE' | remote "bash -s -- '$dir'" || echo unknown
cd "$1" || { echo down; exit 0; }
[ -n "$(game_pids -f '[C]yberpunk2077.exe')" ] || { echo down; exit 0; }
rg=$(ls -t red4ext/logs/redgraph-*.log 2>/dev/null | head -1)
if [ -n "$rg" ] && grep -aq '\[crash\] thread' "$rg"; then
  echo "crash $(grep -a -m1 '\[crash\] thread' "$rg" | cut -c1-200)"
  exit 0
fi
if [ -n "$(game_pids -f '[C]rashReporter.exe')" ]; then
  echo "crash CrashReporter.exe runs"
  exit 0
fi
f=$(ls -t red4ext/logs/tandem-*.log 2>/dev/null | head -1)
[ -n "$f" ] || { echo ok; exit 0; }
size=$(stat -c %s "$f")
c=red4ext/plugins/tandem/tandem.cmd
[ -e "$c" ] || { printf 'coop status\n' >"$c.new" && mv -f "$c.new" "$c"; }
for _ in $(seq 1 20); do
  sleep 1
  [ "$(stat -c %s "$f")" = "$size" ] || { echo ok; exit 0; }
done
rm -f "$c"
echo hang
REMOTE
}

# The REDGraph crash lines, for the evidence.
crash_lines() {
  remote "cd '$dir'; grep -a '\\[crash\\]' \"\$(ls -t red4ext/logs/redgraph-*.log | head -1)\"" 2>&1 || true
}

# class RC LOG EVIDENCE HEALTH NAME: the failure's class (testing.md, "Sweeps").
classify() {
  local rc=$1 log=$2 ev=$3 health=$4 name=$5 line prefix where
  line=$(grep -m1 -E '^  (FAIL|ABORT): ' "$log" | sed 's/^  [A-Z]*: //' || true)
  if [ "$rc" = 3 ] || grep -q '^  ABORT: ' "$log"; then
    echo abort
    return
  fi
  case $health in crash*) echo crash && return ;; hang) echo hang && return ;; esac
  if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then
    echo timeout
    return
  fi
  if is_by_hand "$name"; then
    echo by-hand
    return
  fi
  if grep -qE '(mock player: join|coop join) :[0-9]' "$log"; then
    echo dns
    return
  fi
  if [ -n "$ev" ] && grep -qE 'needs a value|^usage: |unknown option|unknown flag' "$ev/peer.log" 2>/dev/null; then
    echo peer-args
    return
  fi
  case $line in
  *'game thread silent'*) echo hang && return ;;
  *'referee: ['*) echo referee && return ;;
  *'script hooks ran'*) echo threads && return ;;
  'degraded: '*) echo degraded && return ;;
  *'not in its test state'* | *'world stands still after its test reset'*) echo reset && return ;;
  *'is not running this build'*) echo launch && return ;;
  *' is of another build: '*) echo recording && return ;;
  *"pilot's routine"*) echo pilot && return ;;
  *'did not hold, the rest ran'*) echo misses && return ;;
  esac
  # Before its test (tools/scenario.sh: a staging helper, or `staged` not
  # reached): nothing is known of what it tests.
  if grep -q '^  STAGING FAILED ' "$log"; then
    echo staging
    return
  fi
  if [ -n "$ev" ] && grep -qE ': no [^:]* within [0-9]+ m$|: nothing there$|: no ground near|nobody in a workspot within' "$ev/game.log" 2>/dev/null; then
    echo location
    return
  fi
  local expected="^no '(.*)' in (the game log|[^ ]+) within"
  if [[ $line =~ $expected ]]; then
    # A line that begins as the pattern does (its text up to the first
    # regex sign, 8 characters at least) is there: reworded, or other
    # values. None: the game never said it.
    where=$ev/game.log
    [ "${BASH_REMATCH[2]}" = 'the game log' ] || where=$ev/peer.log
    # shellcheck disable=SC2001 # (a bracket of regex signs)
    prefix=$(sed 's/[][\\.()*+?{|^$].*//' <<<"${BASH_REMATCH[1]}")
    if [ ${#prefix} -ge 8 ] && grep -qF -- "$prefix" "$where" 2>/dev/null; then echo wording; else echo missing; fi
    return
  fi
  case $line in
  unexpected*) echo unexpected ;;
  *'command not taken'*) echo command ;;
  *) echo other ;;
  esac
}

# sweep_slice RESULTS TAG ENTRY...: the scenarios one at a time on this
# shell's game (TANDEM_INSTANCE: tools/game.sh where), a line each in
# RESULTS. TAG: empty alone; beside other games, the game's name and a space
# (in its progress lines), and results get a 7th column, the game.
sweep_slice() {
  local results=$1 tag=$2 first='' entry name i=0 total log start rc seconds ev state class line where at extra=''
  shift 2
  total=$#
  : >"$results"
  where=$("$game" where) || return 2
  eval "$where"
  local suffix=''
  if [ "$instance" != main ]; then
    suffix=-on-$instance
    # (Its scenarios need not ask the game machine for its folder again.)
    export GAME_DIR=$dir
  fi
  [ -z "$tag" ] || extra=$'\t'$instance
  # SWEEP_RUNNING_FIRST=1: the group the game already runs as first (--risk has
  # an order of its own).
  local entries=("$@") runs_as=''
  [ "${SWEEP_RUNNING_FIRST:-0}" != 1 ] || runs_as=$(remote "sed 's/^[^ ]* //' '$dir/red4ext/plugins/tandem/.started' 2>/dev/null" </dev/null || true)
  if [ -n "$runs_as" ] && [ -z "$risk" ]; then
    mapfile -t entries < <(printf '%s\n' "$@" | python3 tools/sweep-order.py --running "$runs_as")
    [ ${#entries[@]} = "$total" ] || entries=("$@")
  fi
  for entry in "${entries[@]}"; do
    name=${entry%%$'\t'*}
    i=$((i + 1))
    log=$out/$name.log
    start=$SECONDS rc=0
    # timeout signals its whole process group: the scenario's subshells and
    # mock players too.
    # (No terminal: a background process group reading it would stop.)
    timeout -k 15 "$limit" "$scenario" "$name" </dev/null >"$log" 2>&1 || rc=$?
    first=''
    # A staging that failed says nothing of the test: once more, from a new
    # reset, the first try's output kept (NAME.staging.log) and named in the
    # result. A second one is the result (SWEEP_STAGING_TRIES=1: no second).
    if [ "$rc" != 0 ] && [ "${SWEEP_STAGING_TRIES:-2}" -gt 1 ] && [ "$rc" != 124 ] &&
      grep -q '^  STAGING FAILED ' "$log" && [[ $(health) == ok* ]]; then
      cp "$log" "$out/$name.staging.log"
      printf '[%s%d/%d] %-28s staging failed, once more: %s\n' "$tag" "$i" "$total" "$name" \
        "$(grep -m1 '^  FAIL: ' "$log" | cut -c9-128)"
      first="staging failed first: $(grep -m1 '^  FAIL: ' "$log" | cut -c9- | tr '\t' ' ' | cut -c1-200)"
      rc=0
      timeout -k 15 "$limit" "$scenario" "$name" </dev/null >"$log" 2>&1 || rc=$?
    fi
    seconds=$((SECONDS - start))
    if [ "$rc" = 0 ]; then
      # (What happened in it: its PASS line.)
      line=$(sed -nE 's/^  PASS \([0-9]+ s\): //p' "$log" | tail -1 | tr '\t' ' ' | cut -c1-300)
      printf '%s\tPASS\t%s\tpass\t%s\t%s\n' "$name" "$seconds" "${line}${first:+ ($first)}" "$extra" >>"$results"
      # (After a staging made again: a pass, but none a later sweep may skip on.)
      if [ -z "$first" ]; then
        mkdir -p "$(dirname "$passes")"
        printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$(fingerprint "$name")" "$(date +%F)" "$instance" "$core_print" >>"$passes"
      fi
      printf '[%s%d/%d] %-28s PASS %4d s  %s\n' "$tag" "$i" "$total" "$name" "$seconds" "${line:0:120}"
      continue
    fi
    ev=$(sed -n 's/^  evidence: //p' "$log" | tail -1)
    state=$(health)
    case $state in
    crash* | hang | down)
      if [ -z "$ev" ]; then
        ev=.cache/scenarios/$name-$(date +%H%M%S)$suffix
      fi
      mkdir -p "$ev"
      cp "$log" "$ev/scenario.log"
      # The stacks first: a stopped game's are gone.
      # (Kept already when the scenario itself failed on it: once a run.)
      if at=$(timeout 360 "$game" crash-evidence </dev/null 2>/dev/null); then
        awk '{ print "  " $0 }' <<<"$at" >>"$log"
        cp "$(sed -n 's/^crash-evidence: //p' <<<"$at")/bt.txt" "$ev/bt.txt" 2>/dev/null || true
      fi
      if [ ! -s "$ev/bt.txt" ] && [ "$state" != down ]; then
        timeout 240 "$game" bt </dev/null >/dev/null 2>&1 && cp "$cache/re/bt.txt" "$ev/bt.txt" || echo "  (no backtrace)" >>"$log"
      fi
      [ "${state%% *}" != crash ] || crash_lines >"$ev/crash.txt"
      timeout 90 "$game" stop </dev/null >/dev/null 2>&1 || true
      echo "  sweep: $state: backtraces in $ev/bt.txt, the game stopped" >>"$log"
      ;;
    esac
    class=$(classify "$rc" "$log" "$ev" "$state" "$name")
    # Not in its test state: what the last one left (a menu, the phone) would
    # fail every later one too; the next ensure starts a fresh game.
    # (Nor one whose world stands still after its reset: 143 in a row,
    # 2026-12-25. The partner's: the partner is stopped, ours runs on.)
    if [ "$class" = reset ] && [ "${state%% *}" = ok ]; then
      if grep -qE "^  FAIL: the partner game('s world stands still| is not in its test state)" "$log" && [ -n "${TANDEM_PARTNER:-}" ]; then
        (
          unset GAME_DIR
          TANDEM_INSTANCE=$TANDEM_PARTNER timeout 90 "$game" stop
        ) </dev/null >/dev/null 2>&1 || true
        echo "  harness: the partner is not in its test state: stopped, the next pair starts it" >>"$log"
      else
        timeout 90 "$game" stop </dev/null >/dev/null 2>&1 || true
        echo "  harness: not in its test state: the game stopped, the next one starts it" >>"$log"
      fi
    fi
    # A co-op menu choice (a join, a host) lasts for the game's run and no
    # test reset takes it back: one that failed before its own restore would
    # leave the game joining an address for every later scenario.
    if [ "${state%% *}" = ok ] && grep -qE '^[^#]*cmd coop (join|pick|host|new)' "$(file_of "$name")"; then
      timeout 90 "$game" stop </dev/null >/dev/null 2>&1 || true
      echo "  harness: a co-op menu choice may be left: the game stopped, the next one starts it" >>"$log"
    fi
    line=$(grep -m1 -E '^  (FAIL|ABORT): ' "$log" | sed 's/^  //' | tr '\t' ' ' | cut -c1-300 || true)
    [ -n "$line" ] || line="exit $rc$([ "$rc" = 124 ] && echo ", stopped after $limit s")"
    [ -z "$first" ] || line="$line ($first)"
    printf '%s\tFAIL\t%s\t%s\t%s\t%s%s\n' "$name" "$seconds" "$class" "$line" "${ev:--}" "$extra" >>"$results"
    printf '[%s%d/%d] %-28s FAIL %4d s  %-10s %s\n' "$tag" "$i" "$total" "$name" "$seconds" "$class" "${line:0:120}"
    [ "$class" != abort ] || {
      echo "== ${tag}the scripts do not compile: the sweep stops"
      return 0
    }
  done
}

# The partner game of the pairs ("# needs two games"), brought up as they
# want it (co-op off, this build: tools/scenario.sh partner_join's ensure)
# while the others run, instead of at the first pair's partner_join (a
# start of 3 to 5 min after ours, every pair batch, 2026-11-29). Each start
# is noted in TANDEM_PARTNER_STATE ($out/partner.state: "ok", or a "fail
# REASON" line per start that failed since): two in a row, every later
# pair fails at once with the reason. Starts one at a time beside ours
# (TANDEM_PARALLEL: tools/game.sh's start lock).
export TANDEM_PARTNER_STATE=$out/partner.state
: >"$TANDEM_PARTNER_STATE"
needs_partner=''
if [ -n "${TANDEM_PARTNER:-}" ]; then
  for entry in "${ordered[@]}" "${pairs[@]}"; do
    [[ $entry == *$'\t'*'two games, '* ]] && needs_partner=1 && break
  done
fi
# partner_prep OURPORT: in this shell (its caller puts it in the background).
# The partner's port as tools/scenario.sh takes it: its own, or ours + 100.
partner_prep() {
  local pport
  pport=${TANDEM_PARTNER_PORT:-$(tools/instance.sh port "$TANDEM_PARTNER")}
  [ "$pport" != "$1" ] || [ -n "${TANDEM_PARTNER_PORT:-}" ] || pport=$(($1 + 100))
  (
    unset GAME_DIR PILOT_INSTANCE
    export TANDEM_PARALLEL=1 TANDEM_INSTANCE=$TANDEM_PARTNER TANDEM_GAME_PORT=$pport
    echo "== partner $TANDEM_PARTNER: brought up for the pairs (co-op off, port $pport)"
    # shellcheck disable=SC2086 # (PARTNER_KEYS: tandem.ini keys, split)
    if timeout 1200 "$game" ensure off ${PARTNER_KEYS:-} </dev/null >>"$out/partner-prep.log" 2>&1; then
      echo ok >"$TANDEM_PARTNER_STATE"
      echo "== partner $TANDEM_PARTNER: up"
    else
      echo "fail $(tail -1 "$out/partner-prep.log")" >>"$TANDEM_PARTNER_STATE"
      echo "== partner $TANDEM_PARTNER: did not start ($out/partner-prep.log)"
    fi
  )
}
# Before the pairs: the prep's end, and once more when it failed.
partner_ready() {
  [ -z "${prep_pid:-}" ] || wait "$prep_pid" || true
  prep_pid=''
  grep -qx ok "$TANDEM_PARTNER_STATE" || partner_prep "$1"
}
prep_pid=''

# The library's saves (tools/saves.sh) stay in place between scenarios; the
# instances' own come back at the end, whatever ends the sweep.
own_saves() {
  local g
  for g in $(printf '%s\n' "${TANDEM_INSTANCE:-a}" "${games[@]}" "${TANDEM_PARTNER:-}" | sed '/^$/d; /^main$/d' | sort -u); do
    (unset GAME_DIR && TANDEM_INSTANCE=$g timeout 180 "$game" saves-end </dev/null) || echo "== $g: its own saves are not all back: tools/saves.sh back"
  done
}
if [ "${TANDEM_USE_SAVES:-0}" = 1 ]; then
  export TANDEM_SAVES_KEEP=1
  trap own_saves EXIT
fi
began=$SECONDS
# (The game machine's clock: the dumps are its files.)
began_there=$(remote 'date +%s' 2>/dev/null || date +%s)
if [ ${#recorders[@]} -gt 0 ]; then
  echo "== first, what records them anew: $(printf '%s\n' "${recorders[@]}" | cut -f1 | paste -sd' ' -)"
  (
    tag=''
    if [ "$instances" != 1 ]; then
      # (As the first game's slice has it, below.)
      export TANDEM_PARALLEL=1
      unset TANDEM_INSTANCE PILOT_INSTANCE TANDEM_GAME_PORT TANDEM_PARTNER
      export TANDEM_INSTANCE=${games[0]}
      TANDEM_GAME_PORT=27450
      [ -z "$regression" ] || TANDEM_GAME_PORT=27550
      export TANDEM_GAME_PORT
      if [ "${games[0]}" != main ]; then
        unset GAME_DIR
        export INSTANCE_DISPLAY=${INSTANCE_DISPLAY:-headless}
      fi
      tag="${games[0]} "
    fi
    sweep_slice "$out/results-first.txt" "$tag" "${recorders[@]}"
  ) || true
fi
if [ "$instances" = 1 ]; then
  echo "== sweep: ${#ordered[@]} scenarios, at most $limit s each: $results"
  if [ -n "$needs_partner" ]; then
    # Ours takes the start lock too (one start at a time).
    export TANDEM_PARALLEL=1
    ours_port=$("$game" where | sed -n 's/^port=//p')
    partner_prep "$ours_port" &
    prep_pid=$!
    # (The pairs come last in the order: the prep is waited for before them.)
    mapfile -t solo < <(printf '%s\n' "${ordered[@]}" | awk -F'\t' '$2 !~ /two games, /')
    mapfile -t paired < <(printf '%s\n' "${ordered[@]}" | awk -F'\t' '$2 ~ /two games, /')
    [ ${#solo[@]} = 0 ] || sweep_slice "$out/results-solo.txt" '' "${solo[@]}"
    partner_ready "$ours_port"
    sweep_slice "$out/results-paired.txt" '' "${paired[@]}"
    cat "$out/results-solo.txt" "$out/results-paired.txt" 2>/dev/null >"$results"
    rm -f "$out/results-solo.txt" "$out/results-paired.txt"
  else
    sweep_slice "$results" '' "${ordered[@]}"
  fi
  if [ -f "$out/results-first.txt" ]; then
    cat "$results" >>"$out/results-first.txt"
    mv "$out/results-first.txt" "$results"
  fi
else
  # Beside each other (docs/architecture/two-instances.md, "Sweeps on two
  # games"): the Steam game as instance 0, port 27450; instance k on port
  # 27450 + 100 k, headless unless INSTANCE_DISPLAY says otherwise, started
  # beside the Steam game (a test game: tools/game.sh records the one it
  # starts, and tools/instance.sh takes only that one for ours);
  # every game stops only its own mock players, starts and deploys one at a
  # time (TANDEM_PARALLEL).
  # (The regression set's games are both instances, on their own ports:
  # ours 27550, the partner 100 above, as its pairs take them after.)
  port_base=27450 first=1
  [ -z "$regression" ] || port_base=27550 first=0
  for g in "${games[@]:first}"; do
    tools/instance.sh dir "$g" >/dev/null || {
      echo "sweep: no instance $g on the game machine (tools/instance.sh create $g)" >&2
      exit 2
    }
  done
  echo "== sweep: ${#ordered[@]} scenarios on ${games[*]}, at most $limit s each: $results"
  slice_pids=()
  # Ctrl-C: each slice's scenario (timeout signals its group), then the slice.
  trap 'for p in "${slice_pids[@]}"; do pkill -TERM -P "$p"; kill "$p"; done 2>/dev/null; exit 130' INT TERM
  for k in "${!games[@]}"; do
    mapfile -t mine < <(printf '%s\n' "${sliced[@]}" | awk -F'\t' -v k="$k" '$3 == k { print $1 "\t" $2 }')
    [ ${#mine[@]} -gt 0 ] || continue
    (
      export TANDEM_PARALLEL=1
      unset TANDEM_INSTANCE PILOT_INSTANCE TANDEM_GAME_PORT
      export TANDEM_INSTANCE=${games[k]}
      if [ "${games[k]}" != main ]; then
        unset GAME_DIR
        export INSTANCE_DISPLAY=${INSTANCE_DISPLAY:-headless}
      fi
      export TANDEM_GAME_PORT=$((port_base + 100 * k))
      # The partner's own slice plays its single-game scenarios as itself:
      # TANDEM_PARTNER names it only for the pairs after (scenario.sh refuses
      # a game that is its own partner; the slice died at its first one).
      (
        [ "${TANDEM_PARTNER:-}" != "${games[k]}" ] || unset TANDEM_PARTNER
        sweep_slice "$out/results-${games[k]}.txt" "${games[k]} " "${mine[@]}"
      )
      # The partner's slice done: it comes up for the pairs while ours
      # finishes its own.
      if [ -n "$needs_partner" ] && [ ${#pairs[@]} -gt 0 ] && [ "${games[k]}" = "$TANDEM_PARTNER" ]; then
        partner_prep "$port_base"
      fi
    ) &
    slice_pids+=($!)
  done
  # A partner with no slice of its own: brought up at once.
  if [ -n "$needs_partner" ] && [ ${#pairs[@]} -gt 0 ]; then
    partner_slice=''
    for k in "${!games[@]}"; do
      [ "${games[k]}" = "$TANDEM_PARTNER" ] || continue
      grep -qx "$k" < <(printf '%s\n' "${sliced[@]}" | cut -f3) && partner_slice=1
    done
    if [ -z "$partner_slice" ]; then
      partner_prep "$port_base" &
      prep_pid=$!
    fi
  fi
  for p in "${slice_pids[@]}"; do wait "$p" || true; done
  trap - INT TERM
  [ -z "$needs_partner" ] || [ ${#pairs[@]} = 0 ] || partner_ready "$port_base"
  # Then the pairs: ours hosts, the partner joins (tools/scenario.sh's "Two
  # real games"), each game on the port it had.
  if [ ${#pairs[@]} -gt 0 ]; then
    echo "== the two games' ones: ${#pairs[@]} on ${games[0]} and ${games[1]}"
    (
      unset PILOT_INSTANCE GAME_DIR
      export TANDEM_INSTANCE=${games[0]} TANDEM_PARTNER=${games[1]} TANDEM_GAME_PORT=$port_base
      export INSTANCE_DISPLAY=${INSTANCE_DISPLAY:-headless}
      sweep_slice "$out/results-pairs.txt" "${games[0]}+${games[1]} " "${pairs[@]}"
    ) || true
  fi
  # One results.txt, in the sweep's order.
  printf '%s\n' "${recorders[@]}" "${ordered[@]}" "${pairs[@]}" | cut -f1 | awk -F'\t' 'FNR == NR { order[++n] = $1; next } { line[$1] = $0 }
    END { for (i = 1; i <= n; i++) if (order[i] in line) print line[order[i]] }' - "$out"/results-*.txt >"$results"
  awk -F'\t' '{ ran[$7]++; if ($2 == "PASS") passed[$7]++ } END { for (g in ran) printf "== %s: %d/%d passed\n", g, passed[g], ran[g] }' "$results" | sort
fi

# The summary: failures by class, and what the harness did.
passed=$(awk -F'\t' '$2 == "PASS"' "$results" | wc -l)
ran=$(wc -l <"$results")
starts=$(cat "$out"/*.log 2>/dev/null | grep -c '^  launched' || true)
repairs=$(cat "$out"/*.log 2>/dev/null | grep -c '^  harness: ' || true)
echo "== $passed/$ran passed in $(((SECONDS - began) / 60)) min, $starts game starts, $repairs harness repairs: $results"
# Why each start was (tools/game.sh ensure says it), the partner's too.
cat "$out"/*.log 2>/dev/null | sed -nE 's/^  (partner: )?game: starting: (.*)/\1\2/p' | sort | uniq -c | sort -k1,1nr | sed 's/^ */== starts: /'
# The one number (testing.md, "Where the minutes go"): the tests' own seconds
# over the machine's (two games at once count both, so over 100 % can be).
cat "$out"/*.log 2>/dev/null | awk -v wall="$((SECONDS - began))" '/^  time: / { for (i = 2; i < NF; i++) { v = $(i + 1); sub(/,/, "", v); if ($i ~ /^(before|reset|start|join|staging|test|end)$/) t[$i] += v } }
  END { if (wall > 0 && length(t)) printf "== tested: %d min of %d (%d %%); before %d, reset %d, start %d, join %d, staging %d, end %d min\n", t["test"] / 60, wall / 60, t["test"] * 100 / wall, t["before"] / 60, t["reset"] / 60, t["start"] / 60, t["join"] / 60, t["staging"] / 60, t["end"] / 60 }'
awk -F'\t' '$2 == "FAIL" { n[$4]++; s[$4] = s[$4] " " $1 } END { for (c in n) printf "%-11s %3d %s\n", c, n[c], s[c] }' "$results" | sort -k2,2nr
# What the judge of the runs' logs saw, in passes too (tools/run-judge.py).
grep -hE '^  JUDGE: (ours|partner): ' "$out"/*.log 2>/dev/null | cut -d: -f3 | sort | uniq -c | sort -rn |
  awk '{ n = $1; $1 = ""; print "== the judge:" $0 ": " n " time(s)" }' || true
grep -lE '^  JUDGE: ' "$out"/*.log 2>/dev/null | sed 's|.*/|  |; s|\.log$||' || true
# Stagings that failed once, whatever came of the second try.
awk -F'\t' '$5 ~ /staging failed first: / { n++; s = s "\n  " $1 ", then " $2 ": " substr($5, index($5, "staging failed first: ") + 22, 120) } END { if (n) print "== " n " staged again:" s }' "$results"
# Every dump the games wrote meanwhile: a crash no scenario's verdict told
# (it ended for another reason, or passed) fails the sweep.
swept=("${games[@]}")
[ "$instances" != 1 ] || swept=("${TANDEM_INSTANCE:-a}")
dumps=$(for g in $(printf '%s\n' "${swept[@]}" "${TANDEM_PARTNER:-}" | sed '/^$/d' | sort -u); do
  (unset GAME_DIR && TANDEM_INSTANCE=$g timeout 300 "$game" crash-dumps "$began_there" </dev/null) || echo "$g: its dumps could not be read"
done)
if [ -n "$dumps" ]; then
  echo "== the games crashed: $(grep -c . <<<"$dumps") dump(s)"
  awk '{ print "  " $0 }' <<<"$dumps"
else
  echo "== no crash dump from any game"
fi
# A regression run that skipped nothing and ran every one: the weekly full run.
if [ -n "$regression" ] && [ -n "$full" ] && [ "$ran" = "$((${#names[@]} + ${#recorders[@]}))" ]; then
  printf '@full\t-\t%s\t%s\n' "$(date +%F)" "$passed/$ran" >>"$passes"
fi
[ "$passed" = "$ran" ] && [ -z "$dumps" ]
