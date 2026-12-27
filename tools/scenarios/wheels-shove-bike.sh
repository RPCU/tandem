# As host, a partner's bike runs into our standing car at 12 m/s: it gives way on our screen, its rider stays on it (its own game says whether it falls), and it is led back upright
# (off: `m_letsLoose`, a copy is held as before: fails until it is on)
# shellcheck shell=bash disable=SC2317,SC2154
# wheels-ram with a bike: free for less long, nobody holds it up here. (Our
# car driven at a standing one went past it, 2026-12-27.)
# To look at: wheels-ram-hit: the bike knocked aside, leaning, its V on it.
RAM_VEHICLE=Vehicle.v_sportbike2_arch_player
source tools/scenarios/wheels-ram.sh
