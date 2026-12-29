# shellcheck shell=bash
# Read by the staged tools/scenario.sh just before it runs its scenarios
# (stage.py puts the line in): tells the fake game what is read and marked,
# and which searches are for a line that must NOT be there.

# fg_quiet NAME...: what these functions look for is no wish for a line.
fg_quiet() {
  local name
  for name in "$@"; do
    declare -F "$name" >/dev/null || continue
    eval "fg_real_$(declare -f "$name")"
    eval "$name() { local -x FAKEGAME_NOWISH=1; fg_real_$name \"\$@\"; }"
  done
}
fg_quiet stalled reject reject_peer reject_partner at_most fail ensure reset repair teardown alone \
  others_now on_game_thread no_silent_fallback partner_checks leave_checks watchdog_lines past_loading \
  settled_lines psettled_lines settled_before await_settled query pquery world_runs peers_running \
  judge_logs judge_pass says_staged leaves_the_game ensure_of says_happened happened_said misses_end \
  value_holds change_holds expect_value expect_changed numeric lost_ground stands own_peers pkill recordings_here recording_fits peer mirror_sync fresh_vrecord spot

# fg_said BEFORE NAME ARGS: a word to the fake game, then the real function.
fg_tell() {
  local name=$1 words=$2
  declare -F "$name" >/dev/null || return 0
  eval "fg_told_$(declare -f "$name")"
  eval "$name() { [ -n \"\${FAKEGAME_NOWISH:-}\" ] || fgc $words; fg_told_$name \"\$@\"; }"
}
# (The variables are the harness's, read as the function runs.)
# shellcheck disable=SC2016
{
  fg_tell since 'read ours "$dir/$mark_file" "$mark_line"'
  fg_tell psince 'read partner "$pdir/$pmark_file" "$pmark_line"'
  fg_tell mark 'mark ours'
  fg_tell pmark 'mark partner'
  fg_tell expect_degraded 'degraded "$1"'
}
# fg_source WHERE NAME...: the log these helpers look in. (A bare
# `since | grep` has none: the fake game pairs the two by their shell.)
fg_source() {
  local where=$1 name
  shift
  for name in "$@"; do
    declare -F "$name" >/dev/null || continue
    eval "fg_from_$(declare -f "$name")"
    eval "$name() { local -x FAKEGAME_SOURCE=\${FAKEGAME_SOURCE:-$where}; fg_from_$name \"\$@\"; }"
  done
}
fg_source ours expect await await_report
fg_source partner expect_partner pawait await_preport
fg_source peer expect_peer
fg_source peer2 expect_peer2
tail() {
  case ${*: -1} in
  *peer*.log) [ -n "${FAKEGAME_NOWISH:-}" ] || fgc read peer "${*: -1}" "$(($(FAKEGAME_NOWISH=1 sed -n 's/.*-n +\([0-9]*\).*/\1/p' <<<"$*") - 1))" ;;
  esac
  command tail "$@"
}
