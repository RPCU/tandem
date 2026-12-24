#!/usr/bin/env bash
# tools/try.sh against two folders that answer as games do (no game, no
# network: an `ssh` of our own runs the remote part here).
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
games=()
trap 'kill "${games[@]}" 2>/dev/null || true; rm -rf "$box"' EXIT
mkdir "$box/bin"
cat >"$box/bin/ssh" <<'SSH'
#!/usr/bin/env bash
exec bash -c "${!#//\/data\/Steam\/tandem-instances/$BOX}"
SSH
chmod +x "$box/bin/ssh"
export BOX=$box TANDEM_INSTANCES=$box PATH=$box/bin:$PATH TANDEM_SSH_MUX=0
game() { # NAME: takes tandem.cmd, says the command, then an answer (0.3 s later: "slow")
  local dir=$box/$1/game log cmd text
  log=$dir/red4ext/logs/tandem-2026-01-01-00-00-00.log cmd=$dir/red4ext/plugins/tandem/tandem.cmd
  mkdir -p "$(dirname "$log")" "$(dirname "$cmd")"
  line() { echo "[2026-01-01 00:00:00.000] [info    ] [   320] [tandem] $*" >>"$log"; }
  : >"$box/$1/.tandem-instance"
  line "[script] old: said before"
  while [ -d "$box" ]; do
    if [ -e "$cmd" ] && [ ! -e "$box/$1.frozen" ]; then
      text=$(<"$cmd")
      rm "$cmd"
      line "command: $text"
      case $text in slow*) sleep 0.3 ;; esac
      line "[script] $1 answers $text"
      case $text in vanish) sleep 2.5 && mv "$log" "$log.gone" ;; esac
    fi
    sleep 0.05
  done
}
game a &
games+=($!)
game c &
games+=($!)
sleep 0.5
check() { # NAME WANT-STATUS WANT-REGEX ARGS...
  local name=$1 status=0 want=$2 regex=$3 got
  shift 3
  got=$(tools/try.sh -f "$@" 2>&1) || status=$?
  if [ "$status" != "$want" ] || ! grep -qE -- "$regex" <<<"$got"; then
    echo "try_test: $name: status $status (want $want), said:"
    echo "$got"
    exit 1
  fi
  echo "ok: $name"
}
check "an answer" 0 'a\| 00:00:00.000 \[script\] a answers hello' hello
check "the other game" 0 'c\| .*c answers hello' c:hello
check "both" 0 'c\| .*c answers hi' both:hi
check "a slow answer is waited for" 0 'a answers slow one' 'slow one'
check "a line waited for" 0 'c\| ok: ' c:go 'expect:c:c answers go'
check "a line from before does not count" 1 'said no .old: said before' -t 1 hello 'expect:old: said before'
check "a line that must not come" 1 'a said: .*answers bad' bad 'none:answers bad'
check "only the lines asked for" 0 '^a\| .*answers x$' -g answers x
check "a picture that fails" 1 'no picture of a' shot:x
# (The log gone after the command: read as an error, never as "no such line".)
check "a log that cannot be read" 1 'the log of c cannot be read' c:vanish wait:3 'none:c:answers bad'
touch "$box/a.frozen"
check "a game that takes nothing" 1 "a took no 'x' within 10 s" x
[ ! -e "$box/a/game/red4ext/plugins/tandem/tandem.cmd" ] || {
  echo "try_test: a command not taken was left for a later run"
  exit 1
}
check "never the Steam game" 2 'never the Steam game' -i main x
echo "try_test: all passed"
