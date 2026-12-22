# As a guest, another mod changing our weather: the host's comes back each time, at once, and after three in a minute we are told once that the host's weather stays (mod-compat.md, "Weather is the host's")
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The other mod is played by the test command `weather mod NAME`: the
# native WeatherSystem.SetWeather at once, as WeatherSwitcher or a CET
# console call does. Not a real other mod: the row's last part (a mod's
# own timing, its own priority) needs one installed.
ensure join
# Ours away from the host's first: a weather already the host's is not set
# again, and says nothing (2026-12-20: the save's sunny day).
cmd weather mod 24h_weather_rain
expect 'weather mod: 24h_weather_rain set as a mod would' 5
host_world recordings/npcs.rec --mode idle --body female --weather 24h_weather_sunny
expect 'in the session as player' 30
expect 'world: weather to the host.s 24h_weather_sunny' 30
pause 16 # past the blend: a change from here is not ours
for i in 1 2 3; do
  mark
  cmd weather mod 24h_weather_rain
  expect 'weather mod: 24h_weather_rain set as a mod would' 5
  expect 'world: weather to the host.s 24h_weather_sunny \(true\): ours was changed here' 15
  note "override $i: the host's weather back"
  pause 16
done
expect 'notice: Another mod changes your weather: in co-op the host.s weather stays' 5
reject 'watchdog: game thread silent'
