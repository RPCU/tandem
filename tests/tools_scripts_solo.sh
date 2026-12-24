#!/usr/bin/env bash
# tools/scripts-solo.py on a script machine that answers from a file: what is
# done and not known fails, a known line passes, one of no place fails, what
# our code gave the game is run in its turn. And tools/check-hooks-alone.py on
# the plugin's sources with one word taken out.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
fail() {
  echo "tools_scripts_solo: $1"
  exit 1
}
mkdir -p "$box"/{tools,scripts/tandem,tests/solo}
cp tools/scripts-solo.py "$box/tools/"
cat >"$box/scripts/tandem/A.reds" <<'R'
public class TandemA extends ScriptableSystem {
  private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {}
  private func OnOurs(request: ref<TandemAsk>) -> Void {}
  private func OnHelper(count: Int32) -> Void {} // cb func OnNotThis()
}
public class TandemAsk extends ScriptableSystemRequest {}
public class TandemTickA extends DelayCallback {
  public func Call() -> Void {}
}
@wrapMethod(BikeObject)
protected cb func OnGameAttached() -> Bool { return wrappedMethod(); }
@addMethod(BikeObject)
public func TandemSeat() -> Void {}
R
# The machine: the lines of $box/did whose place it was given, and the planted
# faults, each seen ($box/blind: but for that one).
cat >"$box/machine" <<'M'
#!/usr/bin/env bash
cat "$4" >>"$BOX/places"
sed -n 's/^\(own\|wrap\) \([^ ]*\).*/\2/p' "$4" | while read -r place; do
  awk -F'\t' -v p="$place" '$2 == p' "$BOX/did"
  times=5
  case $place in
  *Faults.OnOrder) printf 'game\t%s\tVehicleObject.ToggleHorn\t5\t\n' "$place" ;;
  *Faults.OnPanel) printf 'game\t%s\tinkWidget.Reparent\t5\t\n' "$place" ;;
  *Faults.OnDispose) printf 'hands\t%s\tTandemWheels.Dispose\t5\t\n' "$place" ;;
  *Faults.OnField) printf 'field\t%s\tStimuliEvent.radius\t5\t\n' "$place" ;;
  *Faults.OnNever) times=0 ;;
  *Faults.OnDies)
    echo "FAIL $place: died of signal 11"
    continue
    ;;
  esac
  ! grep -qx "$place" "$BOX/dead" || times=0
  # Its process died: the machine says so, in no row.
  if grep -qx "died $place" "$BOX/dead"; then
    echo "FAIL $place: died of signal 11"
    continue
  fi
  printf 'ran\t%s\t\t%s\t\n' "$place" "$times"
done | grep -v "$(cat "$BOX/blind")"
M
chmod +x "$box/machine"
export BOX=$box TANDEM_BENCH_LIB=none TANDEM_SOLO_BUNDLE=none TANDEM_SOLO_VM=$box/machine
solo() {
  : >"$box/places"
  python3 "$box/tools/scripts-solo.py" >"$box/said" 2>&1
}
: >"$box/did"
: >"$box/dead"
echo 'no line at all' >"$box/blind"
solo || fail "nothing done, and it fails: $(cat "$box/said")"
for line in 'own TandemA.OnPlayerAttach' 'wrap BikeObject.OnGameAttached' 'added BikeObject.TandemSeat'; do
  grep -qx "$line" "$box/places" || fail "not asked for: $line"
done
if grep -qE 'OnHelper|OnNotThis|OnOurs|TandemTickA' "$box/places"; then fail 'what the game does not call was run'; fi

printf 'engine\tBikeObject.OnGameAttached\tengine::AddSeat\t27\t\n' >"$box/did"
if solo; then fail 'a seat given to every bike passes'; fi
grep -q 'engine: engine::AddSeat: BikeObject.OnGameAttached' "$box/said" || fail "not said: $(cat "$box/said")"
printf 'engine\tBike*\tengine::AddSeat\tits reason\n' >"$box/tools/scripts-solo.known"
solo || fail "a known line does not pass: $(cat "$box/said")"
: >"$box/did"
solo || fail 'a line not seen this time fails'
grep -q 'still needed' "$box/said" || fail 'a line not seen this time is not said'
printf 'engine\tGone.Method\tengine::AddSeat\tits reason\n' >"$box/tools/scripts-solo.known"
if solo; then fail 'a line of a place that is gone passes'; fi
printf 'engine\tBike*\tengine::AddSeat\t\n' >"$box/tools/scripts-solo.known"
if solo; then fail 'a line without a reason passes'; fi
rm "$box/tools/scripts-solo.known"

# A body handed to the plugin, which acts on it a frame later.
printf 'hands\tBikeObject.OnGameAttached\tTandemWheels.Dispose\t3\t\n' >"$box/did"
if solo; then fail 'a body taken out by the plugin passes'; fi
: >"$box/did"
# A place that never ran to its end is no pass, until a line says why.
echo 'BikeObject.OnGameAttached' >"$box/dead"
if solo; then fail 'a place never seen passes'; fi
grep -q 'unseen: it never ran to its end: BikeObject.OnGameAttached' "$box/said" || fail "not said: $(cat "$box/said")"
printf 'unseen\tBikeObject.OnGameAttached\t*\tits reason\n' >"$box/tools/scripts-solo.known"
solo || fail "a place known as unseen fails: $(cat "$box/said")"
rm "$box/tools/scripts-solo.known"
echo 'died BikeObject.OnGameAttached' >"$box/dead"
if solo; then fail 'a place whose process died passes'; fi
grep -q 'unseen: it never ran to its end: BikeObject.OnGameAttached' "$box/said" || fail "died, not said: $(cat "$box/said")"
: >"$box/dead"
# A machine gone blind to one kind of fault.
for fault in OnOrder OnPanel OnDispose OnField; do
  echo "[a-z]*.TandemSoloFaults.$fault.[A-Za-z]" >"$box/blind"
  if solo; then fail "blind to $fault, and it passes"; fi
  grep -q "BLIND: .*$fault" "$box/said" || fail "blind to $fault, not said: $(cat "$box/said")"
done
echo 'no line at all' >"$box/blind"

printf 'gives\tTandemA.OnPlayerAttach\tTandemTickA\t3\t\ngives\tTandemA.OnPlayerAttach\tTandemAsk\t3\t\n' >"$box/did"
solo || fail "$(cat "$box/said")"
grep -qx 'own TandemTickA.Call TandemA.OnPlayerAttach' "$box/places" || fail 'the tick given to the game was not run'
grep -qx 'own TandemA.OnOurs' "$box/places" || fail 'the handler of the request sent was not run'

cp tools/check-hooks-alone.py "$box/tools/"
mkdir -p "$box/plugin"
cp -r plugin/src "$box/plugin/src"
python3 "$box/tools/check-hooks-alone.py" >/dev/null || fail 'the hooks as they are'
sed -i '/alone:/d' "$box/plugin/src/engine/turret.cpp"
if python3 "$box/tools/check-hooks-alone.py" >"$box/said"; then fail 'a hook without its word passes'; fi
grep -q 'turret.cpp' "$box/said" || fail "another hook named: $(cat "$box/said")"
echo 'tools_scripts_solo: passed'
