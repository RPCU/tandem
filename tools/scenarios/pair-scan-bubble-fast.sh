# Two games: the passenger scans at 25 m/s: the shared car crawls on both games, then goes on at its speed (pair-scan-bubble at 25 m/s)
# shellcheck shell=bash disable=SC2034,SC1091 # (read by the scenario it sources)
# needs two games
# To look at: pair-scan-bubble-partner-25: the car and the street on both screens.
SCANNED='partner 25'
source tools/scenarios/pair-scan-bubble.sh
