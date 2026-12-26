#!/usr/bin/env bash
# tools/instance.sh in the staged tree: the verbs tools/game.sh,
# tools/scenario.sh and the scenarios use, answered by the fake game.
name=${2:-fake-a}
case ${1:-} in
dir) echo "$FAKEGAME_ROOT/remote/tandem-instances/$name/Cyberpunk 2077" ;;
port)
  case $name in fake-a) echo 27550 ;; fake-b) echo 27650 ;; *) echo 27750 ;; esac
  ;;
*) exec fgc instance "$@" ;;
esac
