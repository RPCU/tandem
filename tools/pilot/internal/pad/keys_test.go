package pad

import (
	"fmt"
	"strings"
	"sync"
	"testing"
	"time"
)

type recorder struct {
	mu     sync.Mutex
	events []string
	dx, dy int
	closed bool
}

func (r *recorder) Key(sym uint32, down bool) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.events = append(r.events, fmt.Sprintf("%s %v", Binding{Keysym: sym}, down))
	return nil
}

func (r *recorder) Button(b byte, down bool) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.events = append(r.events, fmt.Sprintf("mouse%d %v", b, down))
	return nil
}

func (r *recorder) Move(dx, dy int) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.dx += dx
	r.dy += dy
	return nil
}

func (r *recorder) Close() error { r.closed = true; return nil }

func (r *recorder) take() string {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := strings.Join(r.events, ", ")
	r.events = nil
	return out
}

// A walk's stick is 0.45 long: on a diagonal neither axis passes a third,
// and no key was pressed (street.pilot stood still, 2026-12-21).
func TestKeyDeviceMovesOnASlowDiagonal(t *testing.T) {
	r := &recorder{}
	d := NewKeyDevice(r, DefaultKeymap(), 1000, time.Millisecond)
	defer d.Close()
	_ = d.Stick(LeftStick, -0.32, 0.32)
	if got := r.take(); got != "w true, a true" {
		t.Fatalf("slow forward left: %s", got)
	}
	_ = d.Stick(LeftStick, 0.05, 0.44)
	if got := r.take(); got != "a false" {
		t.Fatalf("slow forward: %s", got)
	}
	_ = d.Stick(LeftStick, 0, 0)
	if got := r.take(); got != "w false" {
		t.Fatalf("stop: %s", got)
	}
}

func TestKeyDeviceMovesAndSprints(t *testing.T) {
	r := &recorder{}
	d := NewKeyDevice(r, DefaultKeymap(), 1000, time.Millisecond)
	defer d.Close()
	_ = d.Stick(LeftStick, 0.7, 0.7)
	if got := r.take(); got != "w true, d true" {
		t.Fatalf("forward right: %s", got)
	}
	// Sprint: Shift stays down after the click, while V moves.
	_ = d.Button(L3, true)
	_ = d.Button(L3, false)
	_ = d.Stick(LeftStick, 0, 1)
	if got := r.take(); got != "shift true, d false" {
		t.Fatalf("sprint: %s", got)
	}
	_ = d.Stick(LeftStick, 0, 0)
	if got := r.take(); got != "w false, shift false" {
		t.Fatalf("stop: %s", got)
	}
	// A click with V at rest lets go at once.
	_ = d.Button(L3, true)
	_ = d.Button(L3, false)
	if got := r.take(); got != "shift true, shift false" {
		t.Fatalf("click at rest: %s", got)
	}
	_ = d.Button(LB, true)
	_ = d.Button(LB, false)
	if got := r.take(); got != "tab true, tab false" {
		t.Fatalf("the scanner: %s", got)
	}
	_ = d.Button(A, true)
	_ = d.Trigger(RT, 0.9)
	_ = d.Trigger(RT, 0.2)
	_ = d.Button(A, false)
	if got := r.take(); got != "space true, mouse1 true, mouse1 false, space false" {
		t.Fatalf("jump and fire: %s", got)
	}
	if err := d.Button(RB, true); err == nil || !strings.Contains(err.Error(), "--keys rb=KEY") {
		t.Fatalf("an unbound button must say how to bind it: %v", err)
	}
}

func TestKeyDeviceLooksAndLetsGo(t *testing.T) {
	r := &recorder{}
	d := NewKeyDevice(r, DefaultKeymap(), 1000, time.Millisecond)
	_ = d.Stick(RightStick, 1, 1) // right and up
	time.Sleep(60 * time.Millisecond)
	_ = d.Stick(RightStick, 0, 0)
	r.mu.Lock()
	dx, dy := r.dx, r.dy
	r.mu.Unlock()
	if dx < 20 || dy > -20 || dx != -dy {
		t.Fatalf("the pointer went %d, %d", dx, dy)
	}
	_ = d.Button(B, true)
	_ = d.Trigger(LT, 1)
	r.take()
	if err := d.Close(); err != nil {
		t.Fatal(err)
	}
	if got := r.take(); got != "c false, mouse3 false" && got != "mouse3 false, c false" {
		t.Fatalf("close: %s", got)
	}
	if !r.closed {
		t.Fatal("the connection stays open")
	}
}

func TestParseKeymap(t *testing.T) {
	m, err := ParseKeymap("lb=alt, rb=e, r3=none, rt=mouse2")
	if err != nil {
		t.Fatal(err)
	}
	if m.Buttons[LB] != (Binding{Keysym: 0xffe9}) || m.Buttons[RB] != (Binding{Keysym: 'e'}) || m.Triggers[RT] != (Binding{Mouse: 2}) {
		t.Fatalf("keymap %s", m)
	}
	if _, ok := m.Buttons[R3]; ok {
		t.Fatal("r3=none unbinds it")
	}
	for _, bad := range []string{"lb", "zz=a", "a=mouse9", "a=enter"} {
		if _, err := ParseKeymap(bad); err == nil {
			t.Errorf("%q must be refused", bad)
		}
	}
}

// display is a recorder that is also the display's keyboard: it holds what
// was pressed, and can lose one key's next release (as V kept walking north
// after a failed walk, two scenarios running: pair-marker-distance
// 2026-12-22).
type display struct {
	recorder
	down map[uint32]bool
	lose uint32
}

func (d *display) Key(sym uint32, down bool) error {
	_ = d.recorder.Key(sym, down)
	d.mu.Lock()
	defer d.mu.Unlock()
	if !down && sym == d.lose {
		d.lose = 0
		return nil
	}
	d.down[sym] = down
	return nil
}

func (d *display) HeldOf(syms []uint32) ([]uint32, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	var out []uint32
	for _, sym := range syms {
		if d.down[sym] {
			out = append(out, sym)
		}
	}
	return out, nil
}

func (d *display) holds(sym uint32) bool {
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.down[sym]
}

// The end of a run lets go of what the display still holds, whatever the
// device's own map says, and names it; with nothing down it names nothing
// and sends nothing.
func TestSweepLetsGoOfWhatTheDisplayHolds(t *testing.T) {
	out := &display{down: map[uint32]bool{}}
	guarded := NewGuarded(NewKeyDevice(out, DefaultKeymap(), 1000, time.Millisecond), time.Second, time.Now(), nil)
	defer guarded.Close()
	_ = guarded.Stick(LeftStick, 0, 1)
	_ = guarded.Button(L3, true)
	out.lose = 'w'
	_ = guarded.Neutral()
	if !out.holds('w') {
		t.Fatal("the test's display should still hold w")
	}
	held, err := guarded.Sweep()
	if err != nil || held != "w (display)" {
		t.Fatalf("swept: %q %v", held, err)
	}
	if out.holds('w') || out.holds(0xffe1) {
		t.Fatal("still held after the sweep")
	}
	out.take()
	if held, err := guarded.Sweep(); err != nil || held != "" {
		t.Fatalf("nothing down: %q %v", held, err)
	}
	if got := out.take(); got != "" {
		t.Fatalf("a sweep with nothing down sent %s", got)
	}
}

// Closing the device (a kill's last resort, serve's end) sweeps too.
func TestCloseLetsGoOfWhatTheDisplayHolds(t *testing.T) {
	out := &display{down: map[uint32]bool{}}
	d := NewKeyDevice(out, DefaultKeymap(), 1000, time.Millisecond)
	_ = d.Stick(LeftStick, 0, 1)
	out.lose = 'w'
	_ = d.Stick(LeftStick, 0, 0)
	_ = d.Close()
	if out.holds('w') || !out.closed {
		t.Fatalf("w held %v, closed %v", out.holds('w'), out.closed)
	}
}

// Driving on a keyboard: RT is W, LT is S, the stick's x A or D, each held
// for its share of every Pulse (the left mouse button fired the gun and
// the car never moved, 2026-12-23).
func TestKeyDeviceDrivesWithKeys(t *testing.T) {
	r := &recorder{}
	d := NewKeyDevice(r, DefaultKeymap(), 1000, time.Hour)
	defer d.Close()
	at := time.Unix(1000, 0)
	d.now = func() time.Time { return at }
	_ = d.Driving(true)
	_ = d.Trigger(RT, 1)
	if got := r.take(); got != "w true" {
		t.Fatalf("full gas: %q", got)
	}
	// A half pedal: held for the first half of each pulse.
	_ = d.Trigger(RT, 0.5)
	if got := r.take(); got != "" {
		t.Fatalf("half gas, early in the pulse: %q", got)
	}
	at = at.Add(Pulse * 6 / 10)
	_ = d.Stick(LeftStick, -0.7, 0)
	if got := r.take(); got != "w false, a true" {
		t.Fatalf("half gas late in the pulse, steering left: %q", got)
	}
	at = at.Add(Pulse * 5 / 10)
	_ = d.Trigger(LT, 0)
	if got := r.take(); got != "w true" {
		t.Fatalf("the next pulse: %q", got)
	}
	_ = d.Trigger(RT, 0)
	_ = d.Trigger(LT, 1)
	_ = d.Stick(LeftStick, 0, 0)
	if got := r.take(); got != "w false, s true, a false" {
		t.Fatalf("brake: %q", got)
	}
	_ = d.Driving(false)
	if got := r.take(); got != "s false" {
		t.Fatalf("out of the car: %q", got)
	}
	// On foot again, RT is the left mouse button.
	_ = d.Trigger(RT, 1)
	if got := r.take(); got != "mouse1 true" {
		t.Fatalf("on foot: %q", got)
	}
}
