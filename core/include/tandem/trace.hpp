#pragma once

// Golden traces (docs/architecture/recordings.md, "Golden traces"): one
// endpoint's whole conversation in a real session, with its time, and what
// it decided: what the network handed each Update, what the game asked it to
// say, what it sent and the events it reported. A replay feeds the same
// inputs, at the same times, to an offline endpoint of today's core
// (Endpoint::Offline, a thread clock) and compares what it sends and reports
// with the recording: a change to core that alters what a recorded session
// does is a diff, with no game. The referee and the pair checks run over the
// replay too (peer/sim, sim/golden.hpp).
//
// File (.ttrace): u32 "TTRC", u16 version, then the header, then entries.
// Every number little-endian; times as unsigned LEB128 deltas from the
// previous entry. An Update with nothing heard, sent or reported is one
// small Idle entry (its timers ran: replayed too). Written as it happens (Recorder: the endpoint's
// Tracer), flushed every second; a crash leaves it readable up to its last whole entry.

#include "tandem/endpoint.hpp"
#include "tandem/protocol.hpp"
#include "tandem/session.hpp"

#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace tandem::trace {
inline constexpr std::uint32_t kMagic = 0x43525454; // "TTRC"
// 2: the header's graceMs and guests (Timing::grace, guests); a trace of 1 is
// read, its grace 0 and its guests kMaxGuests.
inline constexpr std::uint16_t kVersion = 2;

enum class Kind : std::uint8_t {
  Update = 0, // an Update() begins
  Net = 1,    // what Poll() handed it (in that Update)
  Events = 2, // the Update ends: the events it reported
  Call = 3,   // the game's call that said something (Endpoint::Record)
  Out = 4,    // a message sent
  Leave = 5,  // Leave(reason)
  Invoke = 6, // the game's call that says no message of its own (PinNpc...)
  Idle = 7,   // an Update that heard, sent and reported nothing (its timers ran)
  Clock = 8,  // the clock readings since the call before it (`readings`)
};

struct Header {
  std::uint16_t version{kVersion};
  std::uint16_t protocol{proto::kProtocolVersion}; // the recording build's
  bool host{};
  // The endpoint's Identity (its mods' names left out).
  std::string name;
  proto::Body body{};
  bool expansion{true}, tellsMods{}, oldHelloLayout{}, settlesTrades{};
  std::uint16_t speaks{proto::kProtocolVersion}; // Identity::protocol
  proto::Install install;
  std::vector<proto::ModEntry> mods;
  // Its Timing, in milliseconds.
  std::uint32_t timeoutMs{}, takeoverMs{}, digestMs{}, resyncCooldownMs{}, skipAnswerMs{},
      placeWaitMs{}, graceMs{};
  std::uint32_t guests{kMaxGuests}; // Timing::guests (version 2)
  std::uint64_t startUs{};          // net::NowUs() as it began
  std::string note;                 // who recorded it: "tandem-peer host", a scenario's name

  static Header Of(const Endpoint &endpoint, std::string note);
  Identity ToIdentity() const;
  Timing ToTiming() const;
};

struct Entry {
  Kind kind{};
  std::uint64_t atUs{}; // net::NowUs() then (the recording's clock)
  net::Event::Kind net{};
  // Net: the connection; Out: the player it went to (kNoPlayer: everyone).
  std::uint32_t peer{};
  // Net (Received, Malformed), Call, Out: the message as encoded
  // (proto::Encode), so a recording keeps what today's build no longer reads.
  std::vector<std::byte> bytes;
  // Net Disconnected, Leave: the reason. Events: the events' names, in order,
  // each followed by ','.
  std::string text;
  std::uint16_t helloVersion{};            // Net Malformed: PeekHelloVersion (0: none)
  std::uint64_t polledUs{};                // Update, Idle: when Poll() returned (0: as it began)
  std::uint64_t timersUs{};                // Events, Idle: when its timers ran (0: unknown)
  std::vector<Endpoint::Tracer::Arg> args; // Invoke (`text`: the method)
  // Events, Idle: every clock reading the endpoint made in its Update, in
  // order (the replay hands them out again), and what they count from.
  std::vector<std::uint64_t> readings;
  std::uint64_t readingsFromUs{};

  std::optional<proto::Message> Decoded() const;
};

struct Trace {
  Header header;
  std::vector<Entry> entries;
  bool truncated{}; // ended inside an entry (a crash while writing)
  std::uint64_t DurationUs() const {
    return entries.empty() ? 0 : entries.back().atUs - header.startUs;
  }
};

// "Joined", "HostNpcSpawn"... for a SessionEvent alternative.
std::string_view EventName(std::size_t index);

std::vector<std::byte> Encode(const Trace &trace);
std::optional<Trace> Decode(std::span<const std::byte> bytes, std::string &error);
bool Save(const std::filesystem::path &path, const Trace &trace, std::string &error);
std::optional<Trace> Load(const std::filesystem::path &path, std::string &error);

// Records an endpoint (its Tracer) to a file as it goes, or to memory (no
// path). Detach() (or the destructor) before the endpoint goes. Any file
// error stops it (Failed()); past `maxBytes` it stops and says so.
class Recorder : public Endpoint::Tracer {
public:
  struct Options {
    std::filesystem::path path; // empty: memory only (Snapshot())
    std::string note;
    std::uint64_t maxBytes{256ull << 20};
    std::uint64_t flushUs{1'000'000};
  };
  Recorder(Endpoint &endpoint, Options options);
  ~Recorder() override;
  void Detach();
  // What was recorded so far (memory, or the file's).
  Trace Snapshot() const;
  bool Failed() const { return m_failed; }
  bool Full() const { return m_full; }
  std::uint64_t Bytes() const { return m_bytes; }
  std::uint64_t Entries() const { return m_entries; }
  const std::string &Error() const { return m_error; }

  void UpdateBegin(std::uint64_t nowUs) override;
  void Net(const net::Event &event) override;
  void UpdateEnd(const std::vector<SessionEvent> &events) override;
  void Call(const proto::Message &message) override;
  void Out(proto::PlayerId to, const proto::Message &message) override;
  void Left(const std::string &reason) override;
  void Polled(std::uint64_t nowUs) override;
  void Timers(std::uint64_t nowUs) override;
  void Invoke(std::string_view method, std::vector<Endpoint::Tracer::Arg> args) override;

private:
  void Head();
  void FlushCallReadings();
  void Put(const Entry &entry, std::vector<std::byte> &into);
  void Commit(std::vector<std::byte> &bytes);
  void Flush();

  Endpoint *m_endpoint{};
  Options m_options;
  Header m_header;
  std::ofstream m_out;
  std::vector<std::byte> m_memory, m_update, m_pending;
  std::vector<std::uint64_t> m_readings;     // the endpoint's clock readings this Update
  std::vector<std::uint64_t> m_callReadings; // since the last call (Clock entries)
  std::vector<Entry> m_callOuts;             // sent since it, written after them
  bool m_callSink{};
  bool m_inUpdate{}, m_updateBusy{}, m_updateHead{}, m_failed{}, m_full{};
  std::uint64_t m_updateBeginUs{}, m_updatePolledUs{}, m_updateTimersUs{};
  std::uint64_t m_updateUs{}, m_lastUs{}, m_lastFlushUs{}, m_bytes{}, m_entries{};
  std::string m_error;
};

// ---- the replay ----

struct Diff {
  std::uint64_t atUs{}; // since the trace's start
  std::string what;
  std::string Line() const; // "12.345 s: what"
};

struct Report {
  std::size_t steps{}, updates{}, calls{};
  std::size_t unapplied{};   // recorded calls no endpoint call is known for
  std::size_t undecodable{}; // recorded messages today's build does not read
  std::size_t recordedOut{}, replayedOut{};
  std::size_t diffCount{};
  // Updates whose replay read the clock more or fewer times than the
  // recording did: its readings handed to the wrong reads. Not a diff (a
  // golden trace replayed through a core that reads once more), but none
  // in a replay through the core that recorded it.
  std::size_t clockOff{};
  std::vector<Diff> diffs; // the first ones (Options::maxDiffs)
  bool Clean() const { return diffCount == 0; }
  std::string Summary() const;
};

// The game's call a recorded Call message stands for, made again on
// `endpoint` (play::Apply's and play::ApplyHost's, and the rest of the
// calls that say something). `to`: whom it went to (a reward, a reply).
// False: none known.
bool ApplyCall(Endpoint &endpoint, const proto::Message &message,
               proto::PlayerId to = proto::kNoPlayer);
// The same for a recorded Invoke. False: no such method (or its arguments).
bool ApplyInvoke(Endpoint &endpoint, std::string_view method,
                 const std::vector<Endpoint::Tracer::Arg> &args);

class Replayer {
public:
  struct Options {
    std::size_t maxDiffs{20};
  };
  explicit Replayer(const Trace &trace, Options options);
  explicit Replayer(const Trace &trace) : Replayer(trace, Options{}) {}
  ~Replayer();
  Replayer(const Replayer &) = delete;
  Replayer &operator=(const Replayer &) = delete;

  // One recorded step (an Update, a call, the leave) made again and
  // compared; false once the trace is done.
  bool Step();
  void Run() {
    while (Step()) {
    }
  }
  bool Done() const;
  Endpoint &Wire() { return *m_endpoint; }
  const Endpoint &Wire() const { return *m_endpoint; }
  const Report &Result() const { return m_report; }
  // The replay's clock (the recording's, at the current step).
  std::uint64_t NowUs() const { return m_now; }
  // Called inside each step, after it, with the replay's clock set (a
  // referee's Tick, a pair check).
  void OnStep(std::function<void()> callback) { m_onStep = std::move(callback); }
  // Called with the events an Update reported, inside it (its clock readings
  // are the endpoint's: read none).
  void OnEvents(std::function<void(const std::vector<SessionEvent> &)> callback) {
    m_onEvents = std::move(callback);
  }
  // What the last step handed the endpoint and what it sent (pair checks).
  const std::vector<proto::Message> &StepHeard() const { return m_stepHeard; }
  const std::vector<std::pair<proto::PlayerId, proto::Message>> &StepSent() const {
    return m_stepSent;
  }

  // The recorded message the replay's send `sent` stands for, in this step
  // (alike but for clock readings), else nullopt: what a referee watching
  // the replay is shown, so a stamp a microsecond off is the game's.
  std::optional<proto::Message> RecordedFor(const proto::Message &sent);

private:
  class Capture;
  class Clock;
  bool Alike(std::span<const std::byte> recorded, std::span<const std::byte> sent) const;
  void Compare(const std::string &step, const std::vector<const Entry *> &recordedOut,
               const std::string &recordedEvents);
  void AddDiff(std::string what);
  void CountReads();

  const Trace &m_trace;
  Options m_options;
  std::uint64_t m_now{};
  std::unique_ptr<Clock> m_clock;
  const std::vector<std::uint64_t> *m_readings{}; // this Update's, handed out in order
  std::size_t m_readAt{};
  std::size_t m_reads{};                  // the clock reads this Update made
  std::vector<std::uint64_t> m_callClock; // a call step's: its Clock entries' and the next ones'
  std::size_t m_next{};
  std::unique_ptr<Capture> m_capture;
  std::unique_ptr<Endpoint> m_endpoint;
  Report m_report;
  std::function<void()> m_onStep;
  std::function<void(const std::vector<SessionEvent> &)> m_onEvents;
  std::vector<proto::Message> m_stepHeard;
  std::vector<const Entry *> m_stepRecorded;
  std::size_t m_stepOutAt{};
  std::vector<std::pair<proto::PlayerId, proto::Message>> m_stepSent;
};

// ---- scrubbing (what goes into tests/data) ----

struct ScrubOptions {
  // Keep only what happened in the first `keepUs` (0: all), then a Leave.
  std::uint64_t keepUs{};
};
// Players' names to "Player 1", "Player 2"... (the same name the same way in
// each trace of `traces`, the header's too), mods' names to their hash, the
// note to its first word. Traces carry no address.
void Scrub(std::vector<Trace> &traces, const ScrubOptions &options = {});
} // namespace tandem::trace
