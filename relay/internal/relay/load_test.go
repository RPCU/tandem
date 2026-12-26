package relay

import (
	"context"
	"io"
	"log/slog"
	"net"
	"net/netip"
	"os"
	"runtime"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// launchHost, launchGuest: a player of session i, each at an address of its
// own, as strangers are.
func launchHost(i int) netip.AddrPort {
	return netip.AddrPortFrom(netip.AddrFrom4([4]byte{10, 1, byte(i >> 8), byte(i)}), 27450)
}

func launchGuest(i, g int) netip.AddrPort {
	return netip.AddrPortFrom(netip.AddrFrom4([4]byte{10, byte(10 + g), byte(i >> 8), byte(i)}), 40000)
}

func launchSecret(i int) [SecretSize]byte { return [SecretSize]byte{byte(i), byte(i >> 8), 77} }

// The default relay on a busy evening, by simulated time: every place an
// open relay has is taken by strangers with full sessions, each at the
// fullest rate the budget allows, and nobody loses a datagram; the next host
// is told the relay is full; a token holder still gets in; and the place of
// a session that ends is another's.
func TestAFullRelayServesEverySessionItTook(t *testing.T) {
	s := openServer(t)
	now := time.Now()
	const guests = 3
	sessions := s.cfg.MaxOpenSessions
	for i := range sessions {
		if r := openHost(t, s, launchHost(i), launchSecret(i), now); !r.Registered {
			t.Fatalf("host %d: %+v", i, r)
		}
		code := mustHandle(t, s, launchHost(i), RequestCode(launchSecret(i), false), now).Code
		for g := range guests {
			if r := mustHandle(t, s, launchGuest(i, g), ResolveCode(code), now); r.Secret != launchSecret(i) {
				t.Fatalf("guest %d of host %d, by code: %+v", g, i, r)
			}
			if r := mustHandle(t, s, launchGuest(i, g), RegisterGuest(launchSecret(i)), now); r.Channel != uint16(g+1) {
				t.Fatalf("guest %d of host %d: %+v", g, i, r)
			}
		}
	}

	if r := openHost(t, s, launchHost(sessions), launchSecret(sessions), now); r.Error != ErrTooManySession {
		t.Fatalf("a host past the last place: %+v", r)
	}
	if r := mustHandle(t, s, launchHost(sessions), RegisterHost(launchSecret(sessions), token), now); !r.Registered {
		t.Fatalf("a token holder on a full relay: %+v", r)
	}

	// 256 kbit/s each way on each link, in 40 datagrams a second.
	const perSecond = 40
	payload := make([]byte, 256_000/8/perSecond)
	for tick := range 5 * perSecond {
		at := now.Add(time.Duration(tick) * time.Second / perSecond)
		for i := range sessions {
			for g := range guests {
				if out, ok := s.handle(launchGuest(i, g), Data(0, payload), at); !ok || out.to != launchHost(i) {
					t.Fatalf("up, tick %d, session %d, guest %d: lost", tick, i, g)
				}
				if out, ok := s.handle(launchHost(i), Data(uint16(g+1), payload), at); !ok || out.to != launchGuest(i, g) {
					t.Fatalf("down, tick %d, session %d, guest %d: lost", tick, i, g)
				}
			}
		}
	}

	s.forgetForTest(launchHost(0))
	if r := openHost(t, s, launchHost(sessions+1), launchSecret(sessions+1), now.Add(5*time.Second)); !r.Registered {
		t.Fatalf("a host once a place is free: %+v", r)
	}
}

// The same evening over real sockets, on this machine's loopback, each
// player at a 127.x.y.z of its own: what one relay costs. Off unless asked
// for (it takes cores and thousands of datagrams a second):
//
//	TANDEM_RELAY_LOAD=10s go test -run TestLoadOverSockets -v ./internal/relay/
//
// TANDEM_RELAY_AT=127.0.0.1:PORT asks a relay of this machine started apart
// (its own CPU and memory to read), never another's.
func TestLoadOverSockets(t *testing.T) {
	length, err := time.ParseDuration(os.Getenv("TANDEM_RELAY_LOAD"))
	if err != nil {
		t.Skip("TANDEM_RELAY_LOAD is not a length of time")
	}
	cfg := DefaultConfig()
	s := NewServer(cfg, slog.New(slog.NewTextHandler(io.Discard, nil)))
	conns, err := Listen("127.0.0.1:0", min(runtime.NumCPU(), 8))
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	go func() { _ = s.ServeAll(ctx, conns, nil) }()
	at := conns[0].LocalAddr().(*net.UDPAddr)
	if apart := os.Getenv("TANDEM_RELAY_AT"); apart != "" {
		to, err := netip.ParseAddrPort(apart)
		if err != nil || !to.Addr().IsLoopback() {
			t.Fatalf("TANDEM_RELAY_AT: %q is not a relay on this machine", apart)
		}
		at = net.UDPAddrFromAddrPort(to)
	}

	const guests, perSecond = 3, 40
	payload := make([]byte, 256_000/8/perSecond)
	dial := func(a, i int) *net.UDPConn {
		c, err := net.DialUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, byte(10+a), byte(i>>8), byte(i))}, at)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.Close() })
		return c
	}
	var sent, heard atomic.Int64
	var players sync.WaitGroup
	hear := func(c *net.UDPConn) {
		buf := make([]byte, 2048)
		_ = c.SetReadDeadline(time.Now().Add(length + 5*time.Second))
		for {
			n, err := c.Read(buf)
			if err != nil {
				return
			}
			if n > headerSize+2 && buf[4] == byte(typeData) {
				heard.Add(1)
			}
		}
	}
	begin := time.Now()
	type link struct {
		c       *net.UDPConn
		channel uint16
	}
	var links []link
	for i := range cfg.MaxOpenSessions {
		host := dial(0, i)
		sec := launchSecret(i)
		_ = host.SetDeadline(time.Now().Add(5 * time.Second))
		c := ask(t, host, RegisterHost(sec, noToken))
		if r := ask(t, host, RegisterHostOpen(sec, c, SolveChallenge(sec, c))); !r.Registered {
			t.Fatalf("host %d: %+v", i, r)
		}
		for g := range guests {
			guest := dial(1+g, i)
			_ = guest.SetDeadline(time.Now().Add(5 * time.Second))
			r := ask(t, guest, RegisterGuest(sec))
			links = append(links, link{guest, 0}, link{host, r.Channel})
			go hear(guest)
		}
		go hear(host)
	}
	t.Logf("%d sessions of %d players opened in %v", cfg.MaxOpenSessions, guests+1, time.Since(begin))

	for n, l := range links {
		players.Add(1)
		go func() {
			defer players.Done()
			time.Sleep(time.Duration(n) * time.Second / perSecond / time.Duration(len(links)))
			tick := time.NewTicker(time.Second / perSecond)
			defer tick.Stop()
			for end := time.Now().Add(length); time.Now().Before(end); <-tick.C {
				_ = l.c.SetWriteDeadline(time.Now().Add(time.Second))
				if _, err := l.c.Write(Data(l.channel, payload)); err == nil {
					sent.Add(1)
				}
			}
		}()
	}
	players.Wait()
	time.Sleep(300 * time.Millisecond)
	lost := sent.Load() - heard.Load()
	t.Logf("%d datagrams in %v (%d/s): %d lost (%.3f%%)", sent.Load(), length,
		int(float64(sent.Load())/length.Seconds()), lost, 100*float64(lost)/float64(sent.Load()))
	if lost*100 > sent.Load() {
		t.Fatalf("more than one datagram in a hundred lost")
	}
}
