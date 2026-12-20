# This game's resource depot and TweakDB answer every path and record of exceptions.txt: none pruned as stale (a depot that denied Dogtown's paths would leave its open world waiting on a frozen guest)
# shellcheck shell=bash disable=SC2317,SC2034
# regression: passed in game 2026-12-20 (sweep, instance a)
# docs/architecture/story-coop.md, "The exception rule": the stale check
# trusts the depot unless it denies every path (ResourceExists, research
# engine/mods.md, unverified). The shipped file's paths are checked offline
# (tools/exceptions.py), so on 2.51 not one may be stale. The line is said
# on the run's first frame: read from the run's log's start.
ensure host
mark
mark_line=0
expect 'exceptions: [0-9]+ paths and [0-9]+ records asked of this game, 0 stale' 10
reject 'story exception stale'
