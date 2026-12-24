# shellcheck shell=bash disable=SC2154
# chain.sh (local, sourced by the ride shots after common.sh): back-to-back 60 s ride records on both games from chain_start to chain_stop
# (the plugin caps a record at 60 s and refuses one while another runs: each starts about 0.5 s after the last ends), so a ride is recorded
# from before the copy comes up until everybody is out (the coordinator, 2026-12-23). The chain's loop sends commands beside the shot's:
# each game's commands go one at a time (a lock), as tandem.cmd takes one at a time.
# the locks and the chain's mark in a folder of their own: the take's $out is made only for its evidence (a lock there failed every command)
_chain_dir=/tmp/claude-1000/-home-khoa-Documents-perso-tandem/34ce831b-e097-473e-b39f-e18ef11e879c/scratchpad/chain-locks
mkdir -p "$_chain_dir"
eval "_chain_cmd0() $(declare -f cmd | tail -n +2)"
eval "_chain_pcmd0() $(declare -f pcmd | tail -n +2)"
cmd() { {
  flock 9
  _chain_cmd0 "$@"
} 9>"$_chain_dir/ours.lock"; }
pcmd() { {
  flock 9
  _chain_pcmd0 "$@"
} 9>"$_chain_dir/partner.lock"; }
chain_pid=''
chain_start() { # WHY
  (
    trap 'exit 0' TERM
    while :; do
      pcmd vehicle ride record 60 || true
      cmd vehicle ride record 60 || true
      date +%s >"$_chain_dir/last"
      echo "  record chained $(date +%T.%3N)"
      sleep 60.6 &
      wait $!
    done
  ) &
  chain_pid=$!
  note "records chained from $(date +%T.%3N): $1"
}
chain_stop() { # WHY: the loop ended, then the last record left to run out (written before the take's CSVs are fetched)
  [ -n "$chain_pid" ] || return 0
  kill "$chain_pid" 2>/dev/null || true
  wait "$chain_pid" 2>/dev/null || true
  chain_pid=''
  local last
  last=$(cat "$_chain_dir/last" 2>/dev/null || date +%s)
  while [ $(($(date +%s) - last)) -lt 63 ]; do sleep 1; done
  note "records chained until $(date +%T.%3N): $1"
}
everybody_out() { # the driver out (her pilot), then the partner
  local f
  f=$(
    pilot_file out-end <<P
limit 20
needs veh == 1
act exit
until veh == 0 timeout 12
P
  )
  $game pilot run "$f" >"$out/pilot-out-end.log" 2>&1 || note "pilot out-end: $(grep -E 'FAIL' "$out/pilot-out-end.log" | tail -1)"
  note "driver out $(date +%T.%3N)"
  pcmd vehicle unride >/dev/null 2>&1 || true
  pause 4
  note "partner out $(date +%T.%3N)"
}
