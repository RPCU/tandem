#pragma once

// The recorder (tandem.ini `recorder = on`, docs/architecture/recordings.md):
// what the game sends, or would send to a guest, written as it plays, solo
// or in a session, for later replays and tests.
//
// Segments: `<dir>/YYYYMMDD-HHMMSS.tsession`, one per `segmentUs` (10
// minutes by default), in the recordings' format (tandem/play.hpp, version
// 2): solo or hosting, a session recording (Kind::Session) of what this
// game, as the host (`host`), would tell a guest, with no guest
// (`player` 0); as a guest, a play (Kind::Play, `.tplay`) of its own V.
// play::Load reads them, a crash's partial one too (it ends inside an
// entry at worst; flushed every second). Each closed segment gets
// a line in `<dir>/index.jsonl` (what happened in it, where, what recording
// cost); a segment a crash left without one is indexed at the next start.
// The oldest segments go once the folder is over `maxBytes`.
//
// Safe by design: every file error disables the recorder (logged once), it
// never throws, it only writes inside its folder. Not thread-bound: calls
// are serialized by a lock, and the writing thread is the caller's (the net
// thread or the recorder's own, never the game thread).

#include "tandem/play.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>
#include <filesystem>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace tandem::record {
// What a segment holds, for its index line.
struct Summary {
  std::uint64_t messages{};
  std::uint64_t states{}, poses{}, shots{}, hits{}, npcSpawns{}, vehicleStates{};
  std::uint64_t subtitles{}, choiceHubs{}, calls{}, journal{}, travels{}, deaths{}, items{};
  std::uint64_t teleports{}; // our V moved 50 m or more at once (a fast travel, a load)
  std::uint64_t world{};
  std::optional<proto::Vec3> first, last; // our V's positions
  double distance{};                      // metres our V moved (on foot or driving)

  void Add(const proto::Message &message);
  // "combat", "driving", "scene", "call", "fast travel", "death"... (what to
  // look for in a segment), from the counts.
  std::vector<std::string> Tags() const;
};

struct Options {
  std::filesystem::path dir;            // the recordings folder (created)
  std::uint64_t segmentUs{600'000'000}; // 10 minutes of host clock
  std::uint64_t maxBytes{2ull << 30};   // 2 GB
  std::uint64_t flushUs{1'000'000};
  bool solo{}; // no session (in the index)
  play::Kind kind{play::Kind::Session};
  proto::PlayerId player{}; // Session: the guest it was for (0: none); Play: ours
  proto::PlayerId host{1};  // the host's id (solo: ours)
  proto::Body body{};
};

// What a game with no session records (`tandem.ini` `recorder`, and
// `recorder_full` for the rest; recordings.md, "The recorder"): its own
// senders, run as a host's would be for a guest, by stream. In a session
// none run for the recorder: the session's own do, and the record tap hears
// them.
inline constexpr std::uint32_t kSoloBase = 1;     // our V (state, look, held items, seat, car,
                                                  // shots, pose, life), the world's time and
                                                  // weather, the NPCs, the street, combat
inline constexpr std::uint32_t kSoloStory = 2;    // journal, tracked quest, scene tier and flags,
                                                  // subtitles, choice hubs, calls
inline constexpr std::uint32_t kSoloTime = 4;     // our V's time effects
inline constexpr std::uint32_t kSoloTravel = 8;   // our fast travels, as regroup offers
inline constexpr std::uint32_t kSoloLoot = 16;    // our drops, machines' drops, important items
inline constexpr std::uint32_t kSoloDevices = 32; // the devices' states, as a host says them
inline constexpr std::uint32_t kSoloFull =
    kSoloStory | kSoloTime | kSoloTravel | kSoloLoot | kSoloDevices;

// The streams a game's senders run for the recorder now: none in a
// session or when it does not record; the base ones solo; all of them solo
// with `full` (recorder_full).
std::uint32_t SoloStreams(bool recording, bool session, bool full);
// The stream a message our game submitted belongs to (one kSolo* bit):
// the solo writer keeps it only when that stream runs. A device's question
// or request (a guest's) belongs to none: solo, nobody would answer it.
std::uint32_t SoloStreamOf(const proto::Message &message);

// One index.jsonl line (no trailing newline).
struct IndexLine {
  std::string file;
  std::string started; // local "YYYY-MM-DD HH:MM:SS"
  double seconds{};
  std::uint64_t bytes{};
  bool solo{};
  bool partial{}; // a crash's segment, indexed afterwards
  Summary summary;
  std::string cost; // a JSON object (the caller's measurements), "" none
};
std::string FormatIndex(const IndexLine &line);
// The `file` of each line of an index (to find segments without one).
std::vector<std::string> IndexedFiles(const std::string &text);

// Deletes the oldest segments (by name) of `dir` until it holds at most
// `maxBytes` of them; `keep` (the open one) is never deleted. Returns the
// names deleted.
std::vector<std::string> Prune(const std::filesystem::path &dir, std::uint64_t maxBytes,
                               const std::string &keep = {});

// "YYYYMMDD-HHMMSS" for a wall clock time (local time).
std::string SegmentName(std::int64_t unixSeconds);

class Recorder {
public:
  using Log = std::function<void(const std::string &)>;
  // The caller's cost measurements for the segment that closes (a JSON object).
  using Cost = std::function<std::string()>;

  // Opens the folder: indexes what a crash left, prunes. False: disabled
  // (the reason went to `log`).
  bool Start(Options options, Log log, Cost cost = {});
  // `hostUs`: when it was sent, on the session's clock (solo: the local one).
  void Add(std::uint64_t hostUs, const proto::Message &message);
  // Closes a segment that ran its time, flushes; call a few times a second.
  void Tick(std::uint64_t hostUs);
  // Closes the current segment now (the next message opens one).
  void Cut();
  // What the next segments are (a session started or ended): closes the
  // current one.
  void Switch(bool solo, play::Kind kind, proto::PlayerId player, proto::PlayerId host);
  void Stop();

  bool Active() const;
  bool Failed() const;
  std::string Current() const; // the open segment's file name, "" none
  std::uint64_t Segments() const;

private:
  bool OpenSegment(std::uint64_t hostUs);
  void CloseSegment(bool partial);
  void Fail(const std::string &why);
  void WriteIndex(const IndexLine &line);
  void IndexLeftovers();

  mutable std::mutex m_lock;
  Options m_options;
  Log m_log;
  Cost m_cost;
  bool m_started{}, m_failed{};
  play::Writer m_writer;
  std::string m_name, m_startedText;
  std::uint64_t m_startUs{}, m_lastFlushUs{}, m_lastUs{};
  std::uint64_t m_segments{};
  Summary m_summary;
};
} // namespace tandem::record
