#!/usr/bin/env bash
# The story tour's table and its judge, without a game: each moment found in
# what both games say, each measure good, poor or broken where it should be.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/story-judge.py --self-test
python3 tools/story-tour.py --self-test
