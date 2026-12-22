// tandem-pilot plays the real game's V without a human, for tests: it runs
// on the game machine next to the game, reads the pilot state the plugin
// writes, sends tandem its commands and holds a virtual gamepad.
// tools/game.sh pilot starts and stops it; docs/architecture/autopilot.md
// has the design and the routine language.
package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/RPCU/tandem/tools/pilot/internal/guard"
	"github.com/RPCU/tandem/tools/pilot/internal/link"
	"github.com/RPCU/tandem/tools/pilot/internal/pad"
	"github.com/RPCU/tandem/tools/pilot/internal/routine"
	"github.com/RPCU/tandem/tools/pilot/internal/sim"
	"github.com/RPCU/tandem/tools/pilot/internal/spool"
	"github.com/RPCU/tandem/tools/pilot/internal/xtest"
)

const usage = `tandem-pilot: play the game's V for a test

  tandem-pilot check ROUTINE...        parse routines, say what is wrong
  tandem-pilot dry ROUTINE...          play routines on the built-in simulator,
                                       printing the pad events and the
                                       commands the game would get (no game,
                                       no device)
  tandem-pilot run [FLAGS] ROUTINE     play a routine on the running game (by
                                       the serving pilot of the instance when
                                       there is one: the flags are then its)
  tandem-pilot serve [FLAGS]           hold the pad and play the routines "run"
                                       hands over, until stopped or idle: for
                                       a game that must see the pad at launch
  tandem-pilot owner [FLAGS]           is the running game one our tools started?
  tandem-pilot state [FLAGS]           print the plugin's pilot state
  tandem-pilot pad [FLAGS] [SECONDS]   create the virtual pad and hold it at
                                       rest (10 s): to see who picks it up
  tandem-pilot release [FLAGS]         let go of every key and mouse button on
                                       the instance's display (after a pilot
                                       was killed outright)

A game folder that is an instance of tools/instance.sh (INSTANCES/NAME/game)
is driven as that instance: ours when its process carries the instance's
mark, its own save folder, and by default keyboard and mouse sent to its
own gamescope display (DISPLAY=:N), which reach that game and nothing else.

Flags of run, serve, owner, state, pad:
`

type flags struct {
	gameDir    string
	instance   string
	cache      string
	uinput     string
	padKind    string
	focus      string
	focusClass string
	saves      string
	product    string
	idle       float64
	proc       string
	keys       string
	look       float64
	display    string
	keymap     pad.Keymap
	inst       *guard.Instance
}

func parseFlags(args []string) (*flags, []string, error) {
	f := &flags{}
	set := flag.NewFlagSet("tandem-pilot", flag.ContinueOnError)
	home, _ := os.UserHomeDir()
	set.StringVar(&f.gameDir, "game-dir", "/data/Steam/steamapps/common/Cyberpunk 2077", "the game's folder")
	set.StringVar(&f.instance, "instance", "main", "the game instance this pilot drives (its own lock, owner file and pad)")
	set.StringVar(&f.cache, "cache", filepath.Join(home, ".cache", "tandem", "pilot"), "where the lock and owner files live")
	set.StringVar(&f.uinput, "uinput", "/dev/uinput", "the uinput device")
	set.StringVar(&f.padKind, "pad", "auto", "uinput: a virtual pad; keys: keyboard and mouse on the game's own X display (an instance under gamescope); none: script-level actions only; dry: log the events; auto: keys for an instance, else uinput")
	set.StringVar(&f.focus, "focus", "auto", "require: the game's window must have the focus under sway (it is asked for once); display: the game has an X display of its own (gamescope); off: not checked; auto: display for an instance, else require")
	set.StringVar(&f.keys, "keys", "", "keys: bindings over the defaults, BUTTON=KEY,... (a b x y lb rb l3 r3 up down left right lt rt; KEY a letter, digit, space, shift, ctrl, alt, tab, an arrow, mouse1..5 or none)")
	set.Float64Var(&f.look, "look", 1500, "keys: the pointer's speed at full right stick, in pixels a second")
	set.StringVar(&f.display, "display", "", "keys: the X display to send to (default: the game's own DISPLAY)")
	set.StringVar(&f.focusClass, "focus-class", "steam_app_1091500", "the game window's X11 class")
	set.StringVar(&f.saves, "saves", "", "the save folder to watch (default: the game's Proton prefix)")
	set.StringVar(&f.product, "product", "", "the pad's USB product id (default 0x028e; another per instance)")
	set.StringVar(&f.proc, "proc", "/proc", "where processes are listed (tests)")
	set.Float64Var(&f.idle, "idle", 900, "serve: seconds without a routine after which it ends")
	set.Usage = func() {
		fmt.Fprint(os.Stderr, usage)
		set.PrintDefaults()
	}
	if err := set.Parse(args); err != nil {
		return nil, nil, err
	}
	inst, err := guard.FindInstance(f.gameDir)
	if err != nil {
		return nil, nil, err
	}
	f.inst = inst
	if inst != nil {
		// The instance's own cache folder, pad and saves.
		if f.instance == "main" {
			f.instance = inst.Name
		}
		if f.product == "" && inst.Pad != 0 {
			f.product = fmt.Sprintf("%#04x", inst.Pad)
		}
	}
	if f.saves == "" {
		if inst != nil {
			f.saves = inst.Saves()
		} else {
			f.saves = guard.DefaultSaves(f.gameDir)
		}
	}
	switch f.focus {
	case "auto":
		f.focus = "require"
		if inst != nil {
			f.focus = "display"
		}
	case "require", "display", "off":
	default:
		return nil, nil, errors.New("--focus require|display|off|auto")
	}
	switch f.padKind {
	case "auto":
		f.padKind = "uinput"
		if inst != nil {
			f.padKind = "keys"
		}
	case "uinput", "keys", "none", "dry":
	default:
		return nil, nil, errors.New("--pad uinput|keys|none|dry|auto")
	}
	if f.keymap, err = pad.ParseKeymap(f.keys); err != nil {
		return nil, nil, err
	}
	return f, set.Args(), nil
}

func (f *flags) dir() string       { return filepath.Join(f.cache, f.instance) }
func (f *flags) ownerFile() string { return filepath.Join(f.dir(), "game.owner") }

func (f *flags) identity() (pad.Identity, error) {
	id := pad.Xbox360()
	if f.product != "" {
		product, err := strconv.ParseUint(f.product, 0, 16)
		if err != nil {
			return id, fmt.Errorf("--product: %w", err)
		}
		id.Product = uint16(product)
	}
	return id, nil
}

// checkGame finds the running game and says whether we may drive it: an
// instance's when it carries the instance's mark, else the one
// tools/game.sh start wrote in the owner file.
func (f *flags) checkGame() (guard.Process, error) {
	if f.inst != nil {
		return guard.CheckInstance(f.proc, f.inst)
	}
	return guard.CheckOwner(f.proc, f.gameDir, f.ownerFile())
}

// gameDisplay is the X display keys go to: --display, else the game's own,
// which must not be the desktop's (there they would reach whatever has the
// focus).
func (f *flags) gameDisplay(game guard.Process) (string, error) {
	if f.display != "" {
		return f.display, nil
	}
	// An instance's own X server, as instance.sh finds it; else the game's
	// DISPLAY.
	display := ""
	if f.inst != nil {
		display = f.inst.Display()
	}
	if display == "" {
		display = guard.GameDisplay(f.proc, game.PID)
	}
	if display == "" {
		return "", fmt.Errorf("the game (pid %d) has no DISPLAY", game.PID)
	}
	if desktop := os.Getenv("DISPLAY"); desktop != "" && display == desktop {
		return "", fmt.Errorf("the game draws on the desktop's display %s, not one of its own: keys would reach whatever has the focus there (start the instance in gamescope: INSTANCE_DISPLAY=gamescope)", display)
	}
	return display, nil
}

// connect opens the game's X display for keys.
func (f *flags) connect(game guard.Process) (*xtest.Conn, string, error) {
	text, err := f.gameDisplay(game)
	if err != nil {
		return nil, "", err
	}
	display, err := xtest.ParseDisplay(text)
	if err != nil {
		return nil, "", err
	}
	conn, err := xtest.Dial(display, guard.Environ(f.proc, game.PID)["XAUTHORITY"])
	if err != nil {
		return nil, "", err
	}
	return conn, text, nil
}

// device makes the pad this run asked for; game is the running game (keys
// need its display), nil before it runs (serve).
func (f *flags) device(out io.Writer, game *guard.Process) (pad.Device, error) {
	switch f.padKind {
	case "none":
		return noPad{}, nil
	case "dry":
		return pad.NewDry(out), nil
	case "keys":
		if game == nil {
			return nil, errors.New("--pad keys needs the game running (serve is for a pad the game must see at launch)")
		}
		conn, display, err := f.connect(*game)
		if err != nil {
			return nil, err
		}
		fmt.Fprintf(out, "pilot: keyboard and mouse on display %s (%s)\n", display, f.keymap)
		return pad.NewKeyDevice(conn, f.keymap, f.look, 10*time.Millisecond), nil
	}
	id, err := f.identity()
	if err != nil {
		return nil, err
	}

	device, err := pad.OpenUinput(f.uinput, id)
	if err != nil {
		return nil, err
	}
	// The game (or Steam) needs a moment to pick a new pad up.
	time.Sleep(2 * time.Second)
	return device, nil
}

type realClock struct{}

func (realClock) Now() time.Time        { return time.Now() }
func (realClock) Sleep(d time.Duration) { time.Sleep(d) }

// noPad refuses every event: a run with script-level actions only.
type noPad struct{}

var errNoPad = errors.New("this run has no pad (--pad none)")

func (noPad) Button(pad.Button, bool) error           { return errNoPad }
func (noPad) Stick(pad.Stick, float64, float64) error { return errNoPad }
func (noPad) Trigger(pad.Trigger, float64) error      { return errNoPad }
func (noPad) Close() error                            { return nil }

func logTo(out io.Writer) func(string, ...any) {
	return func(format string, args ...any) {
		fmt.Fprintf(out, "pilot: "+format+"\n", args...)
	}
}

func load(path string) (*routine.Routine, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	r, err := routine.Parse(filepath.Base(path), file)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	return r, nil
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	var err error
	code := 0
	switch os.Args[1] {
	case "check":
		code, err = check(os.Args[2:])
	case "dry":
		code, err = dry(os.Args[2:])
	case "run":
		code, err = run(os.Args[2:])
	case "serve":
		code, err = serve(os.Args[2:])
	case "owner":
		code, err = owner(os.Args[2:])
	case "state":
		code, err = showState(os.Args[2:])
	case "pad":
		code, err = holdPad(os.Args[2:])
	case "release":
		code, err = release(os.Args[2:])
	default:
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "pilot:", err)
		if code == 0 {
			code = 1
		}
	}
	os.Exit(code)
}

func check(paths []string) (int, error) {
	if len(paths) == 0 {
		return 2, errors.New("check ROUTINE...")
	}
	bad := 0
	for _, path := range paths {
		r, err := load(path)
		if err != nil {
			fmt.Fprintln(os.Stderr, "pilot:", err)
			bad++
			continue
		}
		fmt.Printf("%s: ok, %d steps, limit %.0f s\n", path, len(r.Steps), r.Limit)
	}
	if bad > 0 {
		return 1, fmt.Errorf("%d routine(s) do not parse", bad)
	}
	return 0, nil
}

// dry plays routines on the simulator: what the pilot would send, and
// whether the routine's own logic holds together.
func dry(paths []string) (int, error) {
	if len(paths) == 0 {
		return 2, errors.New("dry ROUTINE...")
	}
	logf := logTo(os.Stdout)
	failed := 0
	for _, path := range paths {
		r, err := load(path)
		if err != nil {
			return 1, err
		}
		world := sim.New()
		world.Echo = os.Stdout
		// As the game: a new pad is read a moment after its first input.
		world.PadLate = true
		guarded := pad.NewGuarded(world, 500*time.Millisecond, world.Now(), logf)
		logf("dry run of %s on the simulator", path)
		result := routine.Run(r, world, guarded, world, routine.Options{Logf: logf, WakePad: true})
		logf("%s: %s", path, result)
		if !result.Passed {
			failed++
		}
	}
	if failed > 0 {
		return 1, nil
	}
	return 0, nil
}

func owner(args []string) (int, error) {
	f, _, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	game, err := f.checkGame()
	if err != nil {
		return 1, err
	}
	if f.inst != nil {
		display, err := f.gameDisplay(game)
		if err != nil {
			display = "none: " + err.Error()
		}
		fmt.Printf("the running game (pid %d) is instance %s's, on display %s\n", game.PID, f.inst.Name, display)
		return 0, nil
	}
	fmt.Printf("the running game (pid %d) was started by our tools\n", game.PID)
	return 0, nil
}

func showState(args []string) (int, error) {
	f, _, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	game, err := link.Open(f.gameDir)
	if err != nil {
		return 1, err
	}
	st, ok := game.State()
	if !ok {
		return 1, errors.New("no pilot state (the plugin writes it while its pilot is on)")
	}
	fmt.Println(st.Line("seq", "t", "pilot", "ack", "res", "x", "y", "z"))
	return 0, nil
}

// signalled is closed by the first SIGINT, SIGTERM or SIGHUP; a second
// one, or 8 s without the process ending, runs last and exits.
func signalled(last func()) <-chan struct{} {
	stop := make(chan struct{})
	signals := make(chan os.Signal, 2)
	signal.Notify(signals, syscall.SIGINT, syscall.SIGTERM, syscall.SIGHUP)
	go func() {
		<-signals
		close(stop)
		select {
		case <-signals:
		case <-time.After(8 * time.Second):
		}
		last()
		os.Exit(130)
	}()
	return stop
}

// holdPad creates the pad and holds it at rest: nothing is pressed. It
// shows whether the device can be made and who picks it up.
func holdPad(args []string) (int, error) {
	f, rest, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	seconds := 10.0
	if len(rest) == 1 {
		if seconds, err = strconv.ParseFloat(rest[0], 64); err != nil || seconds <= 0 || seconds > 600 {
			return 2, errors.New("pad [SECONDS]")
		}
	}
	lock, err := guard.Lock(filepath.Join(f.dir(), "lock"))
	if err != nil {
		return 1, err
	}
	defer lock.Close()
	id, err := f.identity()
	if err != nil {
		return 2, err
	}
	device, err := pad.OpenUinput(f.uinput, id)
	if err != nil {
		return 1, err
	}
	defer device.Close()
	fmt.Printf("pilot: the pad %q (%04x:%04x) exists for %.0f s, at rest\n", id.Name, id.Vendor, id.Product, seconds)
	stop := signalled(func() { _ = device.Close() })
	select {
	case <-stop:
	case <-time.After(time.Duration(seconds * float64(time.Second))):
	}
	fmt.Println("pilot: the pad is gone")
	return 0, nil
}

// play runs one routine on the game with every guard: the game is the one
// our tools started, its window has the focus, the pad is released however
// the run ends, and no save was written meanwhile. shared is a pad that
// outlives the run (serve), nil to make one for it.
func play(f *flags, path string, shared *pad.Guarded, out io.Writer, stop <-chan struct{}) (int, error) {
	logf := logTo(out)
	r, err := load(path)
	if err != nil {
		return 2, err
	}
	process, err := f.checkGame()
	if err != nil {
		return 1, err
	}
	game, err := link.Open(f.gameDir)
	if err != nil {
		return 1, err
	}
	game.ClearState()

	var focus *guard.Focus
	switch f.focus {
	case "require":
		focus = guard.NewFocus(f.focusClass)
		if err := focus.Take(); err != nil {
			return 1, fmt.Errorf("the game's window: %w", err)
		}
	case "display":
		// Its own display (gamescope): the game has that display's focus,
		// and nothing sent there reaches the desktop.
		if _, err := f.gameDisplay(process); err != nil {
			return 1, err
		}
	}
	if f.inst != nil && f.padKind == "uinput" {
		// A uinput pad is seen by every game on the machine: only when this
		// instance alone reads it (instance.sh starts it with the pad's SDL
		// hint, and every other game must leave that pad out).
		id, err := f.identity()
		if err != nil {
			return 2, err
		}
		if err := guard.PadReachesOnly(f.proc, process, id.Vendor, id.Product); err != nil {
			return 1, err
		}
	}
	saves, savesErr := guard.SnapshotSaves(f.saves)
	if savesErr != nil {
		logf("WARN the save folder %s cannot be read (%v): saves are not watched", f.saves, savesErr)
	}

	guarded := shared
	if guarded == nil {
		device, err := f.device(out, &process)
		if err != nil {
			return 1, err
		}
		guarded = pad.NewGuarded(device, 500*time.Millisecond, time.Now(), logf)
		defer guarded.Close()
		// A second signal, or one the run does not end within 8 s of:
		// released all the same before the process exits (run).
		lastResort.Store(guarded)
		defer lastResort.Store(nil)
	}
	defer func() { _ = guarded.Neutral() }()

	// The dead-man releases the pad if the run hangs.
	done := make(chan struct{})
	defer close(done)
	go func() {
		ticker := time.NewTicker(100 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-done:
				return
			case now := <-ticker.C:
				guarded.Check(now)
			}
		}
	}()

	logf("playing %s on the game (pid %d, instance %s, pad %s, log %s)", path, process.PID, f.instance, f.padKind, game.LogPath())
	guarded.Feed(time.Now())
	result := routine.Run(r, game, guarded, realClock{}, routine.Options{
		Logf:     logf,
		Stop:     stop,
		WakePad:  f.padKind == "uinput",
		WakeKeys: f.padKind == "keys",
		Guard: func() error {
			// Still the game we were allowed to drive, and still in front.
			if _, err := f.checkGame(); err != nil {
				return err
			}
			if focus != nil {
				return focus.Check()
			}
			return nil
		},
	})
	// Whatever ended it (a failed line, its limit, the game gone, a
	// signal): every key and button up, by the pad's account and by the
	// display's (a key it still held kept V walking forward after each
	// teleport of the next two scenarios, pair-marker-distance 2026-12-22).
	if held, err := guarded.Sweep(); held != "" {
		logf("WARN still down at the run's end, let go: %s", held)
	} else if err != nil {
		logf("WARN the keys could not all be checked at the run's end: %v", err)
	}
	if savesErr == nil {
		after, err := guard.SnapshotSaves(f.saves)
		if err != nil {
			logf("WARN the save folder cannot be read again: %v", err)
		} else if changed := saves.Diff(after); len(changed) > 0 {
			for _, line := range changed {
				logf("SAVE %s", line)
			}
			logf("%s: FAIL: the game wrote to its save folder during the run (%d files): the save lock did not hold", path, len(changed))
			return 1, nil
		}
	}
	logf("%s: %s", path, result)
	if !result.Passed {
		return 1, nil
	}
	return 0, nil
}

func run(args []string) (int, error) {
	f, rest, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	if len(rest) != 1 {
		return 2, errors.New("run [FLAGS] ROUTINE")
	}
	// A pilot serves this instance: it plays the routine, with its pad.
	if jobs := spool.Dir(f.dir()); jobs.Server() != 0 {
		if _, err := load(rest[0]); err != nil {
			return 2, err
		}
		path, err := filepath.Abs(rest[0])
		if err != nil {
			return 2, err
		}
		stop := signalled(func() {})
		return jobs.Submit(path, os.Stdout, stop)
	}
	// One pilot per instance.
	lock, err := guard.Lock(filepath.Join(f.dir(), "lock"))
	if err != nil {
		return 1, err
	}
	defer lock.Close()
	stop := signalled(func() {
		if g := lastResort.Load(); g != nil {
			_ = g.Close()
		}
	})
	return play(f, rest[0], nil, os.Stdout, stop)
}

// serve holds the pad and plays the routines handed to it, one at a time,
// until it is stopped or has had none for the idle time: it is never left
// running. Each routine has every guard of a single run.
func serve(args []string) (int, error) {
	f, rest, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	if len(rest) != 0 {
		return 2, errors.New("serve [FLAGS]")
	}
	lock, err := guard.Lock(filepath.Join(f.dir(), "lock"))
	if err != nil {
		return 1, err
	}
	defer lock.Close()
	logf := logTo(os.Stdout)
	device, err := f.device(os.Stdout, nil)
	if err != nil {
		return 1, err
	}
	guarded := pad.NewGuarded(device, 500*time.Millisecond, time.Now(), logf)
	jobs := spool.Dir(f.dir())
	closeAll := func() {
		_ = guarded.Close()
		_ = jobs.Serving(false)
	}
	defer closeAll()
	if err := jobs.Serving(true); err != nil {
		return 1, err
	}
	stop := signalled(closeAll)
	logf("serving instance %s (pad %s): routines from %s; ends after %.0f s without one", f.instance, f.padKind, f.dir(), f.idle)
	last := time.Now()
	for {
		select {
		case <-stop:
			logf("stopped")
			return 0, nil
		default:
		}
		path, log, ok := jobs.Take()
		if !ok {
			// At rest between routines: nothing fed, nothing held.
			guarded.Check(time.Now())
			if time.Since(last).Seconds() > f.idle {
				logf("no routine for %.0f s: the pilot ends", f.idle)
				return 0, nil
			}
			time.Sleep(200 * time.Millisecond)
			continue
		}
		logf("routine %s", path)
		// The job stops when its client asks, or when we are stopped.
		jobStop := make(chan struct{})
		finished := make(chan struct{})
		go func() {
			defer close(jobStop)
			for {
				select {
				case <-stop:
					return
				case <-finished:
					return
				case <-time.After(100 * time.Millisecond):
					if jobs.Stopped() {
						return
					}
				}
			}
		}()
		code, err := play(f, path, guarded, log, jobStop)
		close(finished)
		if err != nil {
			fmt.Fprintln(log, "pilot:", err)
			if code == 0 {
				code = 1
			}
		}
		_ = log.Close()
		_ = jobs.Finish(code)
		logf("routine %s: exit %d", path, code)
		last = time.Now()
	}
}

// release lets go of every key the keymap and the moves use, and every
// mouse button, on the game's display: what a pilot killed outright (no
// time to release) may have left down there.
// keymapSyms is every key (not mouse button) a keymap binds.
func keymapSyms(m pad.Keymap) []uint32 {
	var out []uint32
	for _, b := range m.Buttons {
		if b.Mouse == 0 {
			out = append(out, b.Keysym)
		}
	}
	for _, t := range m.Triggers {
		if t.Mouse == 0 {
			out = append(out, t.Keysym)
		}
	}
	return out
}

// lastResort is the pad a single run made (play), closed by run's signal
// handler when the run does not end in time.
var lastResort atomic.Pointer[pad.Guarded]

func release(args []string) (int, error) {
	f, _, err := parseFlags(args)
	if err != nil {
		return 2, err
	}
	game, err := f.checkGame()
	if err != nil {
		return 1, err
	}
	conn, display, err := f.connect(game)
	if err != nil {
		return 1, err
	}
	defer conn.Close()
	var syms []uint32
	for _, sym := range append([]uint32{'w', 'a', 's', 'd'}, keymapSyms(f.keymap)...) {
		if _, ok := conn.Keycode(sym); sym != 0 && ok {
			syms = append(syms, sym)
		}
	}
	// What the display holds down, said: a pilot that ended without letting
	// go leaves its trace here (each test reset asks, tools/game.sh).
	held, err := conn.HeldOf(syms)
	if err != nil {
		fmt.Printf("pilot: display %s cannot say what is down (%v): every key let go\n", display, err)
		held = syms
	} else if len(held) == 0 {
		fmt.Printf("pilot: nothing was down on display %s\n", display)
	} else {
		var names []string
		for _, sym := range held {
			names = append(names, pad.Binding{Keysym: sym}.String())
		}
		fmt.Printf("pilot: still down on display %s, let go: %s\n", display, strings.Join(names, " "))
	}
	for _, sym := range held {
		_ = conn.Key(sym, false)
	}
	// (The pointer's buttons have no state to read here: let go of each.)
	for b := byte(1); b <= 5; b++ {
		_ = conn.Button(b, false)
	}
	return 0, nil
}
