// tandem-relay forwards co-op traffic between players who cannot reach each
// other directly. See internal/relay for the protocol.
//
//	tandem-relay serve [flags]   run the relay
//	tandem-relay token           print a new host token
//	tandem-relay seal-key        print a new seal key and its public half
package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"expvar"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/netip"
	"os"
	"os/signal"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/RPCU/tandem/relay/internal/relay"
)

func main() {
	if len(os.Args) < 2 {
		usage()
	}
	switch os.Args[1] {
	case "serve":
		if err := serve(os.Args[2:]); err != nil {
			fmt.Fprintln(os.Stderr, "tandem-relay:", err)
			os.Exit(1)
		}
	case "token":
		var t [relay.TokenSize]byte
		_, _ = rand.Read(t[:])
		fmt.Println(hex.EncodeToString(t[:]))
	case "seal-key":
		// The first line is the relay's (--seal-key's file), the second the
		// players' (tandem.ini's relay_key).
		private, public := relay.NewSealKey()
		fmt.Println(hex.EncodeToString(private[:]))
		fmt.Println(hex.EncodeToString(public[:]))
	default:
		usage()
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: tandem-relay serve [flags] | tandem-relay token | tandem-relay seal-key")
	os.Exit(2)
}

// env is a flag's default from the environment (Kubernetes sets these).
func env(name, fallback string) string {
	if v, ok := os.LookupEnv(name); ok {
		return v
	}
	return fallback
}

func serve(args []string) error {
	cfg := relay.DefaultConfig()
	fs := flag.NewFlagSet("serve", flag.ExitOnError)
	udpAddr := fs.String("udp", ":27460", "UDP address players reach")
	frontAddr := fs.String("front", env("TANDEM_RELAY_FRONT", ""),
		"UDP address of the fleet's shared entrance (only redirects; needs --peers)")
	httpAddr := fs.String("http", ":8080", "HTTP address for /healthz, /readyz, /metrics and /debug/vars")
	tokensFile := fs.String("host-tokens", "/etc/tandem-relay/host-tokens", "file of hex host tokens, one per line")
	sealFile := fs.String("seal-key", "/etc/tandem-relay/seal-key",
		"file of the relay's seal key (the first line of tandem-relay seal-key): host tokens and keys may come sealed to it; none: they cannot")
	fs.BoolVar(&cfg.SealedOnly, "sealed-only", env("TANDEM_RELAY_SEALED_ONLY", "") == "on",
		"a host token counts only sealed (needs --seal-key)")
	peers := fs.String("peers", env("TANDEM_RELAY_PEERS", ""),
		"every replica's public address (ip:port), in shard order, comma-separated")
	shard := fs.String("shard", env("TANDEM_RELAY_SHARD", "0"),
		"this replica's index in --peers, or a name ending in it (a StatefulSet pod's: tandem-relay-1)")
	regions := fs.String("regions", env("TANDEM_RELAY_REGIONS", ""),
		"every region's entrance (ip:port), in region order, comma-separated (none: one region)")
	region := fs.Int("region", 0, "this replica's region, an index in --regions (TANDEM_RELAY_REGION)")
	fs.BoolVar(&cfg.ProxyProtocol, "proxy-protocol", env("TANDEM_RELAY_PROXY_PROTOCOL", "") == "on",
		"behind a tunnel sending PROXY v2 headers (playit.gg): take each client's address from them")
	trusted := fs.String("trusted-proxies", env("TANDEM_RELAY_TRUSTED_PROXIES", "127.0.0.1/32,::1/128"),
		"with --proxy-protocol: the only senders taken (CIDRs, comma-separated; a sidecar's loopback by default)")
	readers := fs.Int("readers", min(runtime.NumCPU(), 8), "sockets reading the UDP port at once (SO_REUSEPORT)")
	drain := fs.Duration("drain-timeout", 60*time.Second,
		"on SIGTERM, how long running sessions may go on (no new ones) before the relay exits")
	fs.BoolVar(&cfg.AllowAnyHost, "allow-any-host", false, "let any host open a session, uncapped and with no proof (local testing only)")
	requireToken := fs.Bool("require-token", env("TANDEM_RELAY_REQUIRE_TOKEN", "") == "on",
		"only hosts with a token (no open mode)")
	fs.IntVar(&cfg.PowBits, "pow-bits", cfg.PowBits, "open mode: the proof of work asked of a host, in bits (each doubles its cost)")
	fs.IntVar(&cfg.MaxOpenSessions, "max-open-sessions", cfg.MaxOpenSessions, "open mode: sessions opened with no token, at once")
	fs.IntVar(&cfg.MaxSessionsPerSource, "max-sessions-per-source", cfg.MaxSessionsPerSource,
		"open mode: sessions one IPv4 address or IPv6 /64 hosts with no token")
	openKbps := fs.Int("open-kbps", cfg.OpenRate*8/1000, "open mode: kbit/s per guest link and direction")
	openBurst := fs.Int("open-burst-kb", cfg.OpenBurst/1000, "open mode: kB per guest link and direction at once")
	fs.IntVar(&cfg.MaxSessions, "max-sessions", cfg.MaxSessions, "sessions open at once")
	fs.IntVar(&cfg.MaxHostIDsPerSource, "max-host-ids-per-source", cfg.MaxHostIDsPerSource,
		"host IDs one IPv4 address or IPv6 /64 binds at once (one-click rejoin)")
	fs.IntVar(&cfg.HostLookupBurst, "host-lookup-burst", cfg.HostLookupBurst,
		"lookups by host ID one source may make at once, then one per --host-lookup-interval")
	fs.DurationVar(&cfg.HostLookupInterval, "host-lookup-interval", cfg.HostLookupInterval,
		"after the burst, one lookup by host ID per source this often")
	fs.DurationVar(&cfg.IdleTimeout, "idle", cfg.IdleTimeout, "forget a client silent for this long")
	fs.DurationVar(&cfg.CodeTTL, "code-ttl", cfg.CodeTTL, "how long a join code lives")
	fs.IntVar(&cfg.CodeLookupBurst, "code-lookup-burst", cfg.CodeLookupBurst,
		"join code lookups one address may make at once (then one per 6 s)")
	fs.IntVar(&cfg.MaxCodeFailuresPerMinute, "max-code-failures", cfg.MaxCodeFailuresPerMinute,
		"failed join code lookups per minute, from everyone together, for the whole fleet (each replica takes its share)")
	fs.BoolVar(&cfg.ExpectPublicClients, "expect-public-clients", cfg.ExpectPublicClients,
		"warn when client addresses look rewritten on the way (mostly internal, or all one or two); =false on a LAN or in tests")
	internal := fs.String("internal-cidrs", env("TANDEM_RELAY_INTERNAL_CIDRS", ""),
		"prefixes counted as internal besides private, loopback, link-local and 100.64.0.0/10 (a cluster's pod network), comma-separated")
	_ = fs.Parse(args)
	cfg.OpenRate, cfg.OpenBurst = *openKbps*1000/8, *openBurst*1000
	cfg.Open = !*requireToken

	log := slog.New(slog.NewJSONHandler(os.Stdout, nil))

	var err error
	if cfg.Peers, err = parsePeers(*peers); err != nil {
		return err
	}
	if cfg.Shard, err = parseShard(*shard); err != nil {
		return err
	}
	if cfg.Regions, err = parsePeers(*regions); err != nil {
		return err
	}
	if cfg.InternalPrefixes, err = parsePrefixes("internal-cidrs", *internal); err != nil {
		return err
	}
	cfg.Region = *region
	if v, ok := os.LookupEnv("TANDEM_RELAY_REGION"); ok && !flagSet(fs, "region") {
		if cfg.Region, err = strconv.Atoi(v); err != nil {
			return fmt.Errorf("TANDEM_RELAY_REGION: %q is not an index", v)
		}
	}
	if cfg.TrustedProxies, err = parsePrefixes("trusted-proxies", *trusted); err != nil {
		return err
	}
	if *sealFile != "" {
		key, err := readSealKey(*sealFile)
		switch {
		case err == nil:
			cfg.SealKey = &key
		case !errors.Is(err, os.ErrNotExist):
			return err
		}
	}
	if err := cfg.Validate(); err != nil {
		return err
	}
	if *frontAddr != "" && len(cfg.Peers) == 0 {
		return errors.New("--front sends players to the replicas in --peers: give them")
	}

	switch {
	case cfg.AllowAnyHost:
		log.Warn("any host may open a session, uncapped: do not expose this relay")
	case cfg.Open:
		// Tokens are optional (no file, or --host-tokens=): their holders
		// bypass the open caps.
		if *tokensFile == "" {
			break
		}
		tokens, err := readTokens(*tokensFile)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
		cfg.HostTokens = tokens
	default:
		tokens, err := readTokens(*tokensFile)
		if err != nil {
			return err
		}
		if len(tokens) == 0 {
			return fmt.Errorf("%s has no host token (tandem-relay token makes one)", *tokensFile)
		}
		cfg.HostTokens = tokens
	}

	direct, err := relay.Listen(*udpAddr, *readers)
	if err != nil {
		return err
	}
	var front []*net.UDPConn
	if *frontAddr != "" {
		if front, err = relay.Listen(*frontAddr, 1); err != nil {
			return err
		}
	}
	server := relay.NewServer(cfg, log)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte("ok\n")) })
	// Not ready while draining: the entrance's load balancer stops sending
	// players here.
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, _ *http.Request) {
		if server.Draining() {
			http.Error(w, "draining", http.StatusServiceUnavailable)
			return
		}
		_, _ = w.Write([]byte("ok\n"))
	})
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/plain; version=0.0.4")
		server.WriteMetrics(w)
	})
	expvar.Publish("tandem_relay", expvar.Func(func() any { return server.Snapshot() }))
	mux.Handle("GET /debug/vars", expvar.Handler())
	listener, err := net.Listen("tcp", *httpAddr)
	if err != nil {
		return err
	}
	web := &http.Server{Handler: mux, ReadHeaderTimeout: 5 * time.Second}

	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	go func() {
		if err := web.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Error("http", "err", err)
			stop()
		}
	}()

	// SIGTERM (Kubernetes, systemd): drain, then exit once the sessions are
	// gone or the deadline passed. A second signal exits at once.
	signals := make(chan os.Signal, 2)
	signal.Notify(signals, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		select {
		case <-signals:
		case <-ctx.Done():
			return
		}
		server.Drain()
		deadline := time.Now().Add(*drain)
		tick := time.NewTicker(time.Second)
		defer tick.Stop()
		for {
			sessions, _ := server.Counts()
			if sessions == 0 || !time.Now().Before(deadline) {
				log.Info("drained", "sessions_left", sessions)
				stop()
				return
			}
			select {
			case <-signals:
				stop()
				return
			case <-tick.C:
			}
		}
	}()

	attrs := []any{
		"udp", direct[0].LocalAddr().String(), "readers", len(direct), "http", listener.Addr().String(),
		"host_tokens", len(cfg.HostTokens),
	}
	// The players' relay_key (public): none, nothing comes sealed.
	if cfg.SealKey != nil {
		public, _ := relay.SealPublic(*cfg.SealKey)
		attrs = append(attrs, "seal_key", hex.EncodeToString(public[:]), "sealed_only", cfg.SealedOnly)
	}
	if len(cfg.Peers) > 0 {
		attrs = append(attrs, "shard", cfg.Shard, "replicas", len(cfg.Peers), "self", cfg.Peers[cfg.Shard].String())
	}
	if len(cfg.Regions) > 0 {
		attrs = append(attrs, "region", cfg.Region, "regions", len(cfg.Regions))
	}
	if len(front) > 0 {
		attrs = append(attrs, "front", front[0].LocalAddr().String())
	}
	if cfg.ProxyProtocol {
		attrs = append(attrs, "proxy_protocol", true, "trusted_proxies", *trusted)
	}
	attrs = append(attrs, "open", cfg.Open && !cfg.AllowAnyHost)
	if cfg.Open {
		attrs = append(attrs, "pow_bits", cfg.PowBits, "open_kbps", cfg.OpenRate*8/1000, "max_open_sessions", cfg.MaxOpenSessions,
			"max_sessions_per_source", cfg.MaxSessionsPerSource)
	}
	log.Info("relay up", attrs...)
	err = server.ServeAll(ctx, direct, front)

	shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = web.Shutdown(shutdown)
	return err
}

// parsePrefixes reads a comma-separated list of CIDRs (flag: its name in errors).
func parsePrefixes(flag, text string) ([]netip.Prefix, error) {
	var out []netip.Prefix
	for _, field := range strings.Split(text, ",") {
		if field = strings.TrimSpace(field); field == "" {
			continue
		}
		p, err := netip.ParsePrefix(field)
		if err != nil {
			return nil, fmt.Errorf("--%s: %q is not a CIDR (10.42.0.0/16)", flag, field)
		}
		out = append(out, p.Masked())
	}
	return out, nil
}

func flagSet(fs *flag.FlagSet, name string) bool {
	set := false
	fs.Visit(func(f *flag.Flag) { set = set || f.Name == name })
	return set
}

func parsePeers(text string) ([]netip.AddrPort, error) {
	var out []netip.AddrPort
	for _, field := range strings.Split(text, ",") {
		if field = strings.TrimSpace(field); field == "" {
			continue
		}
		// An address, not a name: the relay makes no DNS query (no egress).
		p, err := netip.ParseAddrPort(field)
		if err != nil {
			return nil, fmt.Errorf("--peers: %q is not ip:port", field)
		}
		out = append(out, p)
	}
	return out, nil
}

// parseShard reads "2" or a name ending in "-2".
func parseShard(text string) (int, error) {
	if i := strings.LastIndexByte(text, '-'); i >= 0 {
		text = text[i+1:]
	}
	n, err := strconv.Atoi(text)
	if err != nil || n < 0 {
		return 0, fmt.Errorf("--shard: %q is not an index", text)
	}
	return n, nil
}

func readTokens(path string) ([][relay.TokenSize]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	var tokens [][relay.TokenSize]byte
	scanner := bufio.NewScanner(f)
	for line := 1; scanner.Scan(); line++ {
		text := strings.TrimSpace(scanner.Text())
		if text == "" || strings.HasPrefix(text, "#") {
			continue
		}
		raw, err := hex.DecodeString(text)
		if err != nil || len(raw) != relay.TokenSize {
			return nil, fmt.Errorf("%s:%d: a token is %d hex bytes", path, line, relay.TokenSize)
		}
		tokens = append(tokens, [relay.TokenSize]byte(raw))
	}
	return tokens, scanner.Err()
}

// readSealKey reads a seal key's file: 64 hex digits, the first line of
// tandem-relay seal-key.
func readSealKey(path string) ([relay.SealKeySize]byte, error) {
	var key [relay.SealKeySize]byte
	text, err := os.ReadFile(path)
	if err != nil {
		return key, err
	}
	line, _, _ := strings.Cut(strings.TrimSpace(string(text)), "\n")
	raw, err := hex.DecodeString(strings.TrimSpace(line))
	if err != nil || len(raw) != relay.SealKeySize {
		return key, fmt.Errorf("%s: a seal key is %d hex bytes (tandem-relay seal-key)", path, relay.SealKeySize)
	}
	return [relay.SealKeySize]byte(raw), nil
}
