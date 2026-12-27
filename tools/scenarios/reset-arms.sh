# The test reset takes off our V what `test arms` installed: mantis blades drawn, then a launcher on the gadget button, then a reset, and our V wears what it did before
# shellcheck shell=bash disable=SC2317
# Until 2026-12-27 the next scenario played with the last one's arms.
ensure host
cmd test arms report
expect 'test arms: installed ' 5
before=$(since | grep -oE 'test arms: installed [^,]+' | tail -1)
cmd test arms Items.MantisBlades
expect 'test arms: Items.MantisBlades \(Cyb_MantisBlades\) installed and drawn' 10
await_report 14 'test arms: installed Items.MantisBlades, held Items.MantisBlades \(Cyb_MantisBlades\)' test arms report
cmd test arms Items.ProjectileLauncher
expect 'test arms: Items.ProjectileLauncher \(Cyb_Launcher\) installed, on the gadget button' 10
await_report 14 'test arms: installed Items.ProjectileLauncher, ' test arms report
mark
reset
expect "test arms: the tests' off our V \(Items.ProjectileLauncher\), its own back" 5
await_report 14 "$before, held " test arms report
happened 2 'arms installed by a test, and off after its reset'
reject 'watchdog: game thread silent'
