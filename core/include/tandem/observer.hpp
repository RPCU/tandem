#pragma once

// The observer (docs/architecture/observer.md; tandem.ini `observer = on`):
// what a play session leaves behind for debugging, with no marking by hand.
// Its platform-independent parts, tested on Linux (tests/observer_test.cpp):
//
// - Classify: which log lines are triggers (a degraded state or fallback, a
//   body respawned, a one-sided copy repaired, an error) and how bad;
// - Ring: the last seconds of the detailed log, in memory, bounded;
// - Limiter: at most one capture per trigger kind a minute, a cap a run;
// - Trail: story messages (the host's as sent, a guest's as heard) and the
//   plugin's own notes as compact rows, only on a change;
// - Tally: the summary (counts per trigger, the worst moments ranked, the
//   quests, scenes and districts seen).
//
// The plugin (plugin/src/observer.hpp) owns the files, the threads and the
// clock; nothing here reads one.

#include "tandem/protocol.hpp"

#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::observer {

enum class Trigger : std::uint8_t {
  Stall,       // the game thread silent long enough to be a crash or a hang
  Degraded,    // a state of the registry started (this game's or another's)
  Fallback,    // a fallback of the registry was taken
  Respawn,     // a body was gone and spawned again (proxy, street vehicle)
  OneSided,    // a copy one game had and the other did not (resync, orphan, missing)
  Error,       // an error line of the plugin
  ScriptError, // a script line that says it failed
  Drift,       // a copy far from where its owner says it is
  Frame,       // a frame over the limit
  Manual,      // asked for (cmd observer capture)
};
inline constexpr std::size_t kTriggers = 10;
const char *NameOf(Trigger kind);
std::optional<Trigger> TriggerNamed(std::string_view name);

// A trigger: its kind, what it is about (the line, or the reason), how bad
// (0..100: ranks the worst moments).
struct Hit {
  Trigger kind{};
  std::string detail;
  double severity{};
};
// Severity of a drift of `metres` and of a frame of `ms`.
double DriftSeverity(float metres);
double FrameSeverity(float ms);
// The frame to judge at a script tick, in us (0: none): `previousUs` the
// last tick (a session's first: the session's start; 0: none), `nowUs`
// this one, and the engine's frames between them (`engineFrames`, the
// longest `engineLongestUs`). A gap that held 3 engine frames or more is a
// pause menu or a loading screen holding the script tick: its longest
// engine frame is the frame. The engine frames before a session's start
// are the save's loading screen, never given here (a loading frame of
// 1370 ms read as the session start's, 2026-11-26).
// A sign of the game's loading screen (`loadingSignUs`, its newest: 0
// none) within kLoadingQuietUs before `previousUs`, or after it: the gap
// is the loading screen's (a fast travel's frames read as a slow frame
// under 2 s), none is judged.
std::uint64_t FrameToJudgeUs(std::uint64_t previousUs, std::uint64_t nowUs,
                             std::uint32_t engineFrames, std::uint64_t engineLongestUs,
                             std::uint64_t loadingSignUs = 0);

// The game's own loading screen (scripts/tandem/Loading.reds: the loading
// screen's controllers, a sign at their start, at each progress the engine
// gives them and every 0.25 s while their widget lives). Shown while the
// game thread has not ticked since its newest sign, and for
// kLoadingQuietUs after it. The watchdog and the observer take it as a
// pause, as the pause menu: the script tick waits behind it, and the
// engine's frames may stop for seconds while the world streams (a loading
// screen of 30 s read as a stall). Up to kLoadingStallUs of engine
// frames silent behind it: past that, a stall all the same.
inline constexpr std::uint64_t kLoadingQuietUs = 1'500'000;
inline constexpr std::uint64_t kLoadingStallUs = 120'000'000;
bool LoadingShown(std::uint64_t loadingSignUs, std::uint64_t lastTickUs, std::uint64_t nowUs);
// The game is paused, not stalled: the engine's frames run (their newest
// `lastEngineFrameUs`, within the last second), or a loading screen is
// shown and they stopped less than kLoadingStallUs ago.
bool HeldNotStalled(std::uint64_t lastEngineFrameUs, bool loadingShown, std::uint64_t nowUs);
// The game's own time skip (the wheel's SetGameTimeByHMS, ours with it:
// Activities.reds MoveClock): its world is rebuilt behind it, and the
// engine's frames may stop for seconds as behind a loading screen (the game
// thread in the GPU driver's frame pacing, sl.reflex and nvapi64, 5.9 and
// 7.2 s after a 3 h skip; the headless partner's skip, nothing: pair-world
// b31, b32; 22.7 s with both games of a pair rebuilding their worlds at
// once on one machine, nothing of ours running in it: pair-world
// 2026-12-21). Held, not stalled, within kSkipStallUs of its sign; a stall
// all the same after that.
inline constexpr std::uint64_t kSkipStallUs = 45'000'000;
bool SkipHeld(std::uint64_t skipSignUs, std::uint64_t nowUs);
// The stall report after a session (plugin/src/stall.cpp): its end takes the
// net thread, and the watchdog with it, so a game that hangs as it leaves
// said nothing (a partner frozen after "controller detached", twice in b30).
// Within kAfterSessionWatchUs of the session's end (`sessionGoneUs`): the
// script tick silent kAfterSessionSilentUs (counted from the end at the
// latest) while the game is not held (HeldNotStalled). Nothing after that
// window, however long the silence: a solo time skip or the game's
// shutdown later on is not a hang as the session left.
inline constexpr std::uint64_t kAfterSessionWatchUs = 60'000'000;
inline constexpr std::uint64_t kAfterSessionSilentUs = 5'000'000;
bool StalledAfterSession(std::uint64_t sessionGoneUs, std::uint64_t lastTickUs, bool held,
                         std::uint64_t nowUs);

// TandemSystem's script tick runs once in an engine frame at most (one
// DelaySystem chain, System.reds Next). Two in one frame, kTwiceFrames
// ticked frames in a row, is a second chain: everything the tick does runs
// twice (a guest that joined from a running game: 578 script ticks for 289
// engine frames, 2026-12-23). TickTwice takes each tick's engine frame (0:
// none counted yet) and answers true once, when it is time to say it.
inline constexpr int kTwiceFrames = 5;
struct TickWatch {
  std::uint64_t frame = 0;
  int inFrame = 0;
  int doubled = 0;
  bool said = false;
};
bool TickTwice(TickWatch &watch, std::uint64_t frame);

// A log line (its text as written, without the time; `level` 'E', 'W', 'I'
// or 'D') that is a trigger, or none. The observer's own lines never are.
std::optional<Hit> Classify(char level, std::string_view line);

// The detailed log of the last `keepUs`, at most `maxBytes` of text.
struct Line {
  std::uint64_t us{};
  char level{};
  std::string text;
};
class Ring {
public:
  explicit Ring(std::uint64_t keepUs = 40'000'000, std::size_t maxBytes = 8u << 20);
  void Push(std::uint64_t us, char level, std::string text);
  // Lines from `fromUs` to `toUs` (inclusive), oldest first.
  std::vector<Line> Between(std::uint64_t fromUs, std::uint64_t toUs) const;
  std::size_t Size() const { return m_lines.size(); }
  std::size_t Bytes() const { return m_bytes; }
  // Lines that left early, the byte cap reached before their time was up.
  std::uint64_t Squeezed() const { return m_squeezed; }

private:
  std::deque<Line> m_lines;
  std::uint64_t m_keepUs;
  std::size_t m_maxBytes, m_bytes{};
  std::uint64_t m_squeezed{};
};

// Whether a trigger is captured: one per kind every `gapUs`, `cap` a run.
class Limiter {
public:
  explicit Limiter(std::uint64_t gapUs = 60'000'000, std::uint32_t cap = 30);
  enum class Verdict { Capture, TooSoon, Capped };
  Verdict Ask(Trigger kind, std::uint64_t nowUs);
  std::uint32_t Taken() const { return m_taken; }
  std::uint32_t Cap() const { return m_cap; }

private:
  std::uint64_t m_gapUs;
  std::uint32_t m_cap, m_taken{};
  std::map<Trigger, std::uint64_t> m_last;
};

// One row of the story trail: `kind` one word (session, phase, scene, cast,
// scene-kind, journal, tracked, call, reward, effect, restrictions, prefabs,
// gates, tier, fast-travel, story-flags, district, epoch, watchdog, trigger,
// capture, summary, observer), `text` one line.
struct Row {
  std::uint64_t us{};
  std::string kind;
  std::string text;
};

class Trail {
public:
  // A story message our game sent (`from` kNoPlayer) or heard (any other
  // `from`; a StoryState or StoryGates names its player itself): its rows,
  // none when it changes nothing the trail shows.
  std::vector<Row> Note(const proto::Message &message, std::uint64_t us,
                        proto::PlayerId from = proto::kNoPlayer);
  // A quest phase resource running: a row the first time this run.
  std::optional<Row> Phase(std::uint64_t resource, std::uint64_t us);
  // The district our V is in (its record's name): a row when it changed.
  std::optional<Row> District(std::string_view name, std::uint64_t us);
  // A session's start or end: what is "now" is forgotten (scenes, gates…);
  // what was seen stays for the summary.
  void Reset();

  // What is going on now, one line (for a capture's context).
  std::string Now() const;
  // Seen this run, in order of first sight.
  const std::vector<std::string> &Districts() const { return m_districts; }
  const std::vector<std::uint32_t> &Quests() const { return m_quests; }
  const std::vector<std::uint64_t> &Scenes() const { return m_scenes; }
  std::size_t Phases() const { return m_phases.size(); }

private:
  struct Per {
    std::uint8_t tier{}, flags{};
    bool stated{};
  };
  std::map<proto::PlayerId, Per> m_story; // StoryState by player (0: ours)
  std::uint64_t m_scene{};
  std::uint32_t m_play{};
  std::vector<proto::SceneActor> m_cast;
  std::uint32_t m_tracked{};
  std::vector<std::uint64_t> m_restrictions, m_prefabs;
  std::int32_t m_gates{-1};
  std::string m_district;
  std::uint64_t m_lastPhase{};
  std::set<std::uint64_t> m_phases;
  std::vector<std::string> m_districts;
  std::vector<std::uint32_t> m_quests;
  std::vector<std::uint64_t> m_scenes;
};

// A trigger that happened (captured or not: `capture` is its file, "" none).
struct Moment {
  std::uint64_t us{};
  Trigger kind{};
  double severity{};
  std::string detail;
  std::string capture;
};

class Tally {
public:
  void Add(Moment moment);
  std::uint32_t Count(Trigger kind) const { return m_counts[static_cast<std::size_t>(kind)]; }
  // The worst `n` moments, worst first (equal ones: earliest first).
  std::vector<Moment> Worst(std::size_t n) const;
  // The summary: `title`, the counts, the worst moments (times as `clock`
  // makes them), the captures written, what the trail saw.
  std::string Summary(std::string_view title, const Trail &trail, std::uint32_t captures,
                      const std::function<std::string(std::uint64_t)> &clock) const;
  static constexpr std::size_t kKeep = 10;

private:
  std::uint32_t m_counts[kTriggers]{};
  std::vector<Moment> m_worst; // the kKeep worst
};

// A TSV field: tabs and line ends become spaces.
std::string Field(std::string_view text);
// Names a journal entry state (gameJournalEntryState) for the trail.
const char *JournalStateName(std::uint8_t state);
} // namespace tandem::observer
