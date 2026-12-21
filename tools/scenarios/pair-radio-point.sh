# Two games, a car's song at the same point: our V (the host) at the wheel of its car with its radio on, the partner's V its passenger; the partner's copy plays the driver's station and song, moved to the driver's point through the sound engine
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "Radio"; research vehicles.md §13.409: the driver's game
# reads its song's point (Wwise's GetSourcePlayPosition on the playing
# sound PostEvent kept) and sends the song's start on the host clock; the
# passenger's game moves its copy's song there (SeekOnEvent).
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# Our car's radio on: its song's point goes with it.
cmd vehicle radio wheel 4
expect 'vehicle radio wheel: station [0-9]+ asked' 10
# Unread, the send says why (RadioSongWhy: its sound not seen posted, or
# posted without a point Wwise reads). INSTANCE_SOUND=null is no reason: a
# null sink is an output device like any other, Wwise plays and posts there.
# Its station's sound of the song posted asking Wwise for no point (the
# sound's flags, research vehicles.md §13.418): no point is ever read, the
# feature goes off, said, and the partner hears the song from its own
# point (declared, not a failure of this scenario).
unread=''
if line=$(await "radio: our car's radio sent: station [0-9]+ .*its song at [0-9]+ ms" 15); then
  echo "  ok: ${line#*\] }"
elif line=$(since | grep -E "engine: radio song position is off: the radio's songs are posted asking Wwise for no point" | tail -1) && [ -n "$line" ]; then
  note "no point to read: ${line#*is off: }"
  expect_degraded 'radio song position'
  unread=1
else
  why=$(since | grep -oE "(its song's point unread|our song's point still unread after [0-9]+ s): .*" | tail -1 || true)
  fail "our car's song point was never read: ${why:-no send logged its reason}"
fi
# The partner rides with us: its copy plays our station, our song, at our point.
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
expect_partner "radio: player 1's car set to the driver's station [0-9]+" 15
if [ -z "$unread" ]; then
  expect_partner "radio: the driver's song (plays here at their point|moved to their point)" 30
fi
shotpair pair-radio-point
if [ -z "$unread" ]; then
  reject 'radio song position is off'
  reject_partner 'radio song position is off'
fi
pcmd vehicle unride
expect_partner "radio: out of player 1.s car: our pocket radio back" 10
