#pragma once

// What tandem costs a frame (docs/architecture/netcode.md, "Frame cost"):
// the script tick section by section (TandemSystem.OnTick marks them with
// TandemNative.PerfMark), the native work on the engine's threads (puppet
// controllers, the pose stream), and the net thread's passes. Every thread
// adds to atomic counters; the net thread reports them once a minute, and
// `tools/game.sh cmd perf` asks for a report now. Free when nobody marks.

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <string>

namespace tandem::plugin {
// The script tick's sections, in TandemSystem.OnTick's order (System.reds
// passes these numbers: keep the two lists the same).
inline constexpr const char *kTickSections[] = {
    "sample",
    "world",
    "npcs",
    "stealth",
    "hacks",
    "takedowns",
    "revive",
    "bodies",
    "events",
    "puppets",
    "drive",
    "transit",
    "elsewhere",
    "visibility",
    "radio",
    "travel",
    "time",
    "attitudes",
    "leaving",
    "shots",
    "tests",
    "degraded",
    "command",
    "join save",
    "pilot",
    "reset",
    "probes",
    // TandemNpcs.Tick in parts (inside "npcs", which keeps its first part:
    // levels, regions' events, hits, our NPCs' animation events).
    "npc share",
    "npc follow",
    "npc proxies",
    "npc ledger",
    "npc check",
    // Inside "npc share": the NPCs admitted to the shared world this round
    // (Admit), and the once-a-second walk over the NPCs that came into the
    // world (RefreshUnlisted). Share marks "npc share" again after each.
    "npc admit",
    "npc unlisted",
    // Inside "npc share" too (the second probe, pair-crowd-crossings
    // 2026-12-23: 28 of 32 slow ticks there, no admission): UpdateQuiet,
    // DropReborn, Around, Budget, the ShareListed calls, HoldBackDue, Sweep
    // and the sends; what is left in "npc share" is the round's own loop.
    "npc quiet",
    "npc reborn",
    "npc around",
    "npc budget",
    "npc listed",
    "npc holdback",
    "npc sweep",
    "npc send",
    // Inside "puppets" (which keeps the ride watch): CheckPuppets, the
    // street, its lights, the police, trespass, the wheels.
    "puppets check",
    "puppets street",
    "puppets lights",
    "puppets police",
    "puppets trespass",
    "puppets wheels",
    // The share's slower part, in slices over the frames (TandemNpcs.Slice,
    // outside "npcs"), and the engine's questions inside the share's
    // per-NPC work, wherever it runs (the round or a slice; each mark
    // returns to the part it came from): the senses (Detected, Notice,
    // KeepSight, TandemShots.Look), health (SayHealth with its god mode,
    // stats and effects, SayPoise, KnockedOut), level and scaling, attitudes,
    // look and seat, the animation sample.
    "npc slices",
    "npc senses",
    "npc health",
    "npc levels",
    "npc attitudes",
    "npc look",
    "npc anims",
    // Inside "drive": what the puppets are heard doing, their flinches, the
    // party HUD (Presence.reds).
    "drive presence",
};
inline constexpr std::size_t kTickSectionCount = std::size(kTickSections);

// Native work timed where it runs.
enum class Work : std::size_t {
  Controller = 0, // a puppet's movement controller (engine job thread), per call
  PoseRead,       // our V's pose read (animation job)
  PoseWrite,      // a puppet's pose written (animation job)
  NetPass,        // one pass of the net thread's loop
  LogWrite,       // a log line written and flushed, its lock's wait included (any thread)
  VRecordText,    // a guest's V record copied for its writer (game thread), per write
  VRecordWrite,   // its write (the writer's thread: tandem/vrecord_writer.hpp)
  Count,
};

// Counts the script notes for the tick (TandemNative.PerfNote), named on a
// slow tick's line.
enum class TickNote : std::size_t {
  Admitted = 0, // NPCs admitted to the shared world in this tick's share round
  Attached,     // NPCs that came into the world, kept for the unlisted walk
  Around,       // NPCs the share round looked at
  Tried,        // candidates the share round asked Admit about (held back ones too)
  Scaled,       // NPCs the share round scaled (each on its turn, npcs::ScaleDue)
  Sampled,      // NPCs whose animation it sampled (npcs::SampleDue), full reads among them
  Listed,       // NPCs the share round gave ShareListed
  Known,        // NPCs we run (m_known) as the round began
  Sliced,       // NPCs whose slower part this tick's slices ran (Npcs.reds Slice)
  Urgent,       // NPCs whose slower part the share round ran at once (npcs::SliceUrgent)
  FullReads,    // NPCs whose animation it read whole (the share round's or a slice's)
  RoundPhase,   // the share round's frame: 1 its first, 2 one of its NPCs', 3 that and its end
  Count,
};

// A tick this long or longer is logged on its own line (test games only:
// 10 ms, so that a round spread over frames is still seen; 50 ms until
// 2026-12-24).
inline constexpr std::uint64_t kSlowTickUs = 10'000;

class Perf {
public:
  static Perf &Get();

  // Game thread: the tick's section `section` begins (0: the tick begins,
  // -1: it ends); the time since the last mark goes to the section before.
  void Mark(int section);
  // Game thread: microseconds since the tick began (0: no tick running).
  float TickUs() const;
  // Game thread: a count for this tick (the last one given wins).
  void Note(TickNote note, std::int32_t value);
  // A test game (tandem.ini `test = on`): each tick of kSlowTickUs or more
  // gets a line of its own (when, which section, the npc parts, the notes),
  // at most one a second, whatever the log level.
  void SetSlowTicks(bool on) { m_slowTicks = on; }
  // Any thread: `us` of `work`.
  void Add(Work work, std::uint64_t us);
  // A summary of what was counted since the last report (and reset).
  std::string Report();

  class Scope {
  public:
    explicit Scope(Work work);
    ~Scope();
    Scope(const Scope &) = delete;
    Scope &operator=(const Scope &) = delete;

  private:
    Work m_work;
    std::uint64_t m_startUs;
  };

private:
  struct Slot {
    std::atomic<std::uint64_t> us{}, count{}, maxUs{};
    void Add(std::uint64_t value);
  };
  std::array<Slot, kTickSectionCount> m_sections;
  std::array<Slot, static_cast<std::size_t>(Work::Count)> m_work;
  Slot m_tick; // the whole tick
  // This tick's time in each section (game thread), added to the slots when
  // it ends: a section marked twice in a tick counts once, its parts summed.
  std::array<std::uint64_t, kTickSectionCount> m_tickUs{};
  std::array<bool, kTickSectionCount> m_tickMarked{};
  std::array<std::int32_t, static_cast<std::size_t>(TickNote::Count)> m_notes{
      -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
  void EndTick(std::uint64_t now, bool ended);
  bool m_slowTicks{false};
  std::uint64_t m_slowLoggedUs{};
  std::uint32_t m_slowSkipped{};
  int m_section{-1};
  std::uint64_t m_sectionStartUs{}, m_tickStartUs{};
  std::atomic<std::uint64_t> m_reportedUs{};
};
} // namespace tandem::plugin
