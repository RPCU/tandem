#pragma once

// Street races' rules (docs/architecture/activities.md, "Races"): the
// standings, a racer's checkpoints on its track, the route read from the
// race quest, when the starter says what, who is paid, and what the HUD's
// list shows. The scripts (scripts/tandem/Races.reds) read the game into
// these values and act on the answers, through `TandemRaceRules`
// (plugin/src/activity_natives.cpp, ActivityNatives.reds). Times are the
// script's engine seconds (Float), distances metres; floats are `float`, as
// the script's.

#include <cstdint>
#include <span>
#include <vector>

namespace tandem::races {
// An NPC racer's id: this bit and its number (proto::kRacerNpc).
inline constexpr std::uint32_t kNpcBit = 0x80000000u;
inline constexpr bool IsNpc(std::uint32_t who) { return (who & kNpcBit) != 0; }
// A checkpoint is passed within this of it.
inline constexpr float kRadius = 25.0f;

// A race's phase (proto kRace*): 1 on the grid, 2 running, 3 over, 4
// abandoned. Open: on the grid or running.
inline constexpr bool Open(std::int32_t phase) { return phase == 1 || phase == 2; }

// ---- The standings ----

struct Racer {
  std::uint32_t who{};
  std::int32_t checkpoint{};
  float at{}; // our engine time of its last checkpoint, or of its finish
  bool finished{};
  bool out{};
};
// Finished first by time, then by checkpoints and who reached its last one
// first; those out last; then the lower id.
bool Ahead(const Racer &a, const Racer &b);
// Everyone in order (indices into `racers`): each put before the first it
// is ahead of, in the order given (the script's insertion).
std::vector<std::int32_t> Order(std::span<const Racer> racers);
// The best place of an NPC racer (kNoPlace: none).
inline constexpr std::int32_t kNoPlace = 1000;
std::int32_t FirstNpc(std::span<const std::uint32_t> who, std::span<const std::int32_t> places);

// ---- Checkpoints on a track ----

// Where along the segment a to b it passes within `radius` of `point`
// (0..1), or -1.
struct Point {
  float x{}, y{}, z{};
};
float Through(const Point &a, const Point &b, const Point &point, float radius);
// A racer's crossing of its checkpoints: how many, when the last (between
// two samples of its track), from which sample it was crossed and looked
// at, how many points were known, finished.
struct Track {
  std::int32_t checkpoint{};
  float at{};
  std::int32_t from{};
  std::int32_t scanned{};
  std::int32_t known{};
  bool finished{};
};
// The checkpoints its track (`trail`, at `times`) went through, in order, at
// the time it did; finished once `count` (> 0) are passed.
Track Credit(Track track, std::span<const Point> trail, std::span<const float> times,
             std::span<const Point> points, std::int32_t count);
// Finished: `count` known and passed.
inline constexpr bool Finishes(std::int32_t count, std::int32_t passed) {
  return count > 0 && passed >= count;
}

// ---- The route from the race quest's data ----

// Pins as the route of the HUD's `count` (indices into the pins, by their
// distance to the start line): as many; one more, the one by the start line
// (within kStartPin) dropped; a lap repeated; else none. None when the first
// is beyond kRouteReach of the start, or the count is beyond kMaxPoints.
inline constexpr float kStartPin = 50.0f;
inline constexpr float kRouteReach = 3000.0f;
inline constexpr std::int32_t kMaxPoints = 64;
std::vector<std::int32_t> FitRoute(std::span<const float> distances, std::int32_t count);

// ---- What is said ----

// When a word says it happened: `ago` seconds before now (< 0: not said,
// `none`).
float AtAgo(float now, float ago, float none);
// A joiner's progress changes its standing.
bool ProgressChanged(std::int32_t checkpoint, bool finished, std::int32_t heardCheckpoint,
                     bool heardFinished);
// The starter's standings: to joiners (or forced, at the end); a board said
// again kBoardEvery when unchanged, kBoardGap at least between two.
inline constexpr float kBoardEvery = 3.0f;
inline constexpr float kBoardGap = 0.5f;
inline constexpr std::int32_t kMaxStandings = 16;
bool StandingsWanted(bool force, std::int32_t joiners);
bool BoardSay(bool force, bool same, float lastBoard, float now);
// A racer's flags (1 finished, 2 out) and how long ago its time was (-1:
// none).
std::int32_t RacerFlags(bool finished, bool out);
float RacerAgo(float at, float now);
// A word of a joiner's (2 join, 4 progress): of the starter's race.
inline constexpr bool TheirsKind(std::int32_t kind) { return kind == 2 || kind == 4; }

// ---- Ours: the race we started ----

// A race running that we never saw the grid of (begun before the session).
bool BegunUnheard(bool racing, bool wasRacing, std::int32_t phase);
// Gone without its HUD's end: running, the racing system said so during
// this run, quiet kGoneQuiet since, not ended.
inline constexpr float kGoneQuiet = 3.0f;
bool RaceGone(bool racing, std::int32_t phase, float seenRunning, float goAt, float endedAt,
              float now);
// When the racing system was last seen running: now while it says so.
float SeenRunning(bool racing, float seenRunning, float now);
// Our race gone (RaceGone): our finish when we finished or passed every
// checkpoint, else we left it.
enum class Gone : std::uint8_t { Keep = 0, Finish = 1, Leave = 2 };
Gone GoneStep(bool gone, bool finished, std::int32_t count, std::int32_t points);
// A checkpoint passed keeps where our V was, kMaxPoints at most.
bool KeepsPoint(std::int32_t points);
// Our V passed a checkpoint: the HUD's fact rose while running.
bool CheckpointPassed(std::int32_t fact, std::int32_t was, std::int32_t phase);
// The route looked for again every kRouteEvery while none, before our first
// checkpoint.
inline constexpr float kRouteEvery = 2.0f;
bool RouteLook(std::int32_t route, std::int32_t points, float routeAt, float now);
// A partner that went quiet kQuiet while racing is out.
inline constexpr float kQuiet = 15.0f;
bool GoneQuiet(std::int32_t phase, std::uint32_t who, std::uint32_t you, bool out, bool finished,
               float heardAt, float now);
// Said again every kInfoEvery; over once everyone finished, or kOverAfter
// after we did.
inline constexpr float kInfoEvery = 2.0f;
inline constexpr float kOverAfter = 60.0f;
bool InfoDue(float lastInfo, float now);
bool RaceOver(float endedAt, bool allDone, float now);
// A reward our V got is our race's while it runs and kRewardFor after.
inline constexpr float kRewardFor = 90.0f;
bool RewardFresh(std::int32_t phase, float endedAt, float now);
bool RewardsChanged(std::int32_t which, std::int32_t current);
// A joiner paid: finished ahead of every NPC racer.
bool PaysJoiner(std::uint32_t who, std::uint32_t you, bool finished, std::int32_t place,
                std::int32_t firstNpc);

// ---- Theirs: a partner's race ----

// The first starter heard keeps us until its race is over or quiet.
bool OtherStarter(std::uint32_t starter, std::uint32_t heard);
// A starter's word of its race (phase `phase`): ignored (said by another
// player, of another starter's race while we follow one, or a race new to
// us already over), a race new to us followed from now, or the one we
// follow. `following`: the starter we follow (0: none) and its race.
enum class Info : std::uint8_t { Ignore = 0, Fresh = 1, Known = 2 };
Info InfoStep(std::uint32_t starter, std::uint32_t player, std::uint32_t following,
              std::uint32_t race, std::uint32_t followingRace, std::int32_t phase);
// Its countdown heard (a word at checkpoint 1), once; its race over (3) or
// abandoned (4).
bool CountdownHeard(std::int32_t checkpoint, bool countdown);
inline constexpr bool InfoEnded(std::int32_t phase) { return phase >= 3; }
// Racing it: out of our race car while it runs, unfinished, timed (Since,
// Waiting) until kCarOutFor, then we left (Left); else In.
inline constexpr float kCarOutFor = 10.0f;
enum class CarOut : std::uint8_t { In = 0, Since = 1, Waiting = 2, Left = 3 };
CarOut CarOutStep(bool inCar, std::int32_t phase, bool finished, float carOutSince, float now);
// Our progress said: a checkpoint passed, our finish, or kProgressEvery
// since the last word.
inline constexpr float kProgressEvery = 2.0f;
bool ProgressDue(std::int32_t checkpoint, std::int32_t before, bool finished, bool wasDone,
                 float lastProgress, float now);
// Its start heard (running now, not before), and what it means for us: 1
// we race (seated in our car), 2 too late (asked or placing), 0 we watch.
bool GoHeard(std::int32_t phase, std::int32_t before);
std::int32_t GoFor(std::int32_t joined);
// Our own rewards are looked at once, joined (in our car or out of it).
bool OwnPayDue(bool paid, std::int32_t joined);
// We won: finished ahead of every NPC racer (first, when none was seen).
bool OwnWon(bool finished, std::int32_t place, std::int32_t npcFirst);

// ---- The HUD's list ----

// Shown with two racers or more, kShownFor after its last word.
inline constexpr float kShownFor = 20.0f;
bool StandingsShown(std::int32_t racers, float standingsAt, float now);
// A partner's race may take our V to its grid (out of whatever it sits in):
// not a V that is down, in a scene (tier 3 or more) or seated in a
// partner's scene ride.
bool MayJoin(bool down, std::int32_t tier, bool seated);
// The list is ours (our race open or just over, and the last board ours).
bool OursShown(std::int32_t phase, float standingsAt, float lastBoard);
// What a line says: 0 out, 1 its time, 2 its checkpoints.
std::int32_t RacerState(bool out, bool finished, float goAt);
} // namespace tandem::races
