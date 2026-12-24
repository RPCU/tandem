"""How long the real engine takes, for a fake game as slow as it: the delays
measured in docs/research/engine/measurements.md ("Delays", read by
tools/engine-delays.py from the logs our runs keep), by the line that tells
the thing is done: (what, line, 9 of 10 by, longest), in seconds."""

import re

DELAYS = [
    ("a body animates", r"puppet \d+: (?:animating|clips)|player \d+: seated in |proxy \d+ seated in ", 1.97, 17.06),
    ("a controller on a body", r"puppet \d+: controller (?:attached|handed)|movement controller back", 0.19, 16.93),
    ("a car's copy", r"copy spawn|its parked copy|street: vehicle \d+ .* spawned", 0.33, 4.72),
    ("out of a seat", r"out of its seat|controller detached", 0.23, 0.34),
    ("a deletion", r"deleted|its body removed|vehicle clear: done", 1.51, 10.04),
    ("a workspot left", r"left workspot|out of any workspot", 4.27, 5.64),
    ("a teleport", r"teleport: settled at ", 2.0, 40.4),
    ("a loading screen", r"a world loaded", 12.5, 12.5),
]


def delay(line, column, only=None):
    """What to add to a line's time: 0 for one the engine has no part in."""
    for name, pattern, *seconds in DELAYS:
        if (only is None or only == name) and re.search(pattern, line):
            return seconds[column]
    return 0.0
