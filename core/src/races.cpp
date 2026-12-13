#include "tandem/races.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::races {
bool Ahead(const Racer &a, const Racer &b) {
  if (a.out != b.out)
    return b.out;
  if (a.finished != b.finished)
    return a.finished;
  if (a.finished)
    return a.at < b.at;
  if (a.checkpoint != b.checkpoint)
    return a.checkpoint > b.checkpoint;
  if (a.at != b.at)
    return a.at < b.at;
  return a.who < b.who;
}

std::vector<std::int32_t> Order(std::span<const Racer> racers) {
  std::vector<std::int32_t> out;
  out.reserve(racers.size());
  for (std::size_t r = 0; r < racers.size(); ++r) {
    bool placed = false;
    for (std::size_t i = 0; i < out.size() && !placed; ++i) {
      if (Ahead(racers[r], racers[static_cast<std::size_t>(out[i])])) {
        out.insert(out.begin() + static_cast<std::ptrdiff_t>(i), static_cast<std::int32_t>(r));
        placed = true;
      }
    }
    if (!placed)
      out.push_back(static_cast<std::int32_t>(r));
  }
  return out;
}

std::int32_t FirstNpc(std::span<const std::uint32_t> who, std::span<const std::int32_t> places) {
  std::int32_t first = kNoPlace;
  for (std::size_t i = 0; i < who.size() && i < places.size(); ++i) {
    if (IsNpc(who[i]) && places[i] < first)
      first = places[i];
  }
  return first;
}

float Through(const Point &a, const Point &b, const Point &point, float radius) {
  const float dx = b.x - a.x;
  const float dy = b.y - a.y;
  const float dz = b.z - a.z;
  const float length = dx * dx + dy * dy + dz * dz;
  float t = 0.0f;
  if (length > 0.0001f)
    t = std::clamp(((point.x - a.x) * dx + (point.y - a.y) * dy + (point.z - a.z) * dz) / length,
                   0.0f, 1.0f);
  const float x = a.x + dx * t - point.x;
  const float y = a.y + dy * t - point.y;
  const float z = a.z + dz * t - point.z;
  return std::sqrt(x * x + y * y + z * z) <= radius ? t : -1.0f;
}

Track Credit(Track track, std::span<const Point> trail, std::span<const float> times,
             std::span<const Point> points, std::int32_t count) {
  if (track.finished)
    return track;
  const auto known = static_cast<std::int32_t>(points.size());
  // New points named since: look again from its last crossing.
  if (track.known != known) {
    track.known = known;
    track.scanned = track.from;
  }
  const auto size = static_cast<std::int32_t>(std::min(trail.size(), times.size()));
  bool going = true;
  while (going && track.checkpoint >= 0 && track.checkpoint < known) {
    const Point &point = points[static_cast<std::size_t>(track.checkpoint)];
    std::int32_t i = std::max(track.scanned, 1);
    float hit = -1.0f;
    while (hit < 0.0f && i < size) {
      hit = Through(trail[static_cast<std::size_t>(i - 1)], trail[static_cast<std::size_t>(i)],
                    point, kRadius);
      if (hit < 0.0f)
        ++i;
    }
    if (hit >= 0.0f) {
      const float before = times[static_cast<std::size_t>(i - 1)];
      track.checkpoint += 1;
      track.at = before + (times[static_cast<std::size_t>(i)] - before) * hit;
      track.from = i;
      track.scanned = i;
    } else {
      track.scanned = std::max(size - 1, 1);
      going = false;
    }
  }
  if (Finishes(count, track.checkpoint))
    track.finished = true;
  return track;
}

std::vector<std::int32_t> FitRoute(std::span<const float> distances, std::int32_t count) {
  std::vector<std::int32_t> out;
  std::vector<std::int32_t> points;
  for (std::size_t i = 0; i < distances.size(); ++i)
    points.push_back(static_cast<std::int32_t>(i));
  if (points.empty() || count <= 0 || count > kMaxPoints)
    return out;
  if (static_cast<std::int32_t>(points.size()) == count + 1) {
    std::int32_t nearest = -1;
    float best = kStartPin;
    for (std::size_t i = 0; i < distances.size(); ++i) {
      if (distances[i] < best) {
        best = distances[i];
        nearest = static_cast<std::int32_t>(i);
      }
    }
    if (nearest >= 0)
      points.erase(points.begin() + nearest);
  }
  const auto n = static_cast<std::int32_t>(points.size());
  if (n == 0 || distances[static_cast<std::size_t>(points[0])] > kRouteReach)
    return out;
  if (n == count)
    return points;
  // Laps: the same checkpoints again.
  if (n >= 2 && n < count && count % n == 0) {
    for (std::int32_t k = 0; k < count; ++k)
      out.push_back(points[static_cast<std::size_t>(k % n)]);
  }
  return out;
}

float AtAgo(float now, float ago, float none) { return ago >= 0.0f ? now - ago : none; }

bool ProgressChanged(std::int32_t checkpoint, bool finished, std::int32_t heardCheckpoint,
                     bool heardFinished) {
  return heardCheckpoint != checkpoint || heardFinished != finished;
}

bool StandingsWanted(bool force, std::int32_t joiners) { return joiners != 0 || force; }

bool BoardSay(bool force, bool same, float lastBoard, float now) {
  if (force)
    return true;
  if (same && now - lastBoard < kBoardEvery)
    return false;
  return !(now - lastBoard < kBoardGap);
}

std::int32_t RacerFlags(bool finished, bool out) { return (finished ? 1 : 0) + (out ? 2 : 0); }

float RacerAgo(float at, float now) { return at > 0.0f ? std::max(now - at, 0.0f) : -1.0f; }

bool BegunUnheard(bool racing, bool wasRacing, std::int32_t phase) {
  return racing && !wasRacing && !Open(phase);
}

bool RaceGone(bool racing, std::int32_t phase, float seenRunning, float goAt, float endedAt,
              float now) {
  return !racing && phase == 2 && seenRunning > 0.0f && seenRunning >= goAt &&
         now - seenRunning > kGoneQuiet && endedAt == 0.0f;
}

float SeenRunning(bool racing, float seenRunning, float now) { return racing ? now : seenRunning; }

Gone GoneStep(bool gone, bool finished, std::int32_t count, std::int32_t points) {
  if (!gone)
    return Gone::Keep;
  return finished || Finishes(count, points) ? Gone::Finish : Gone::Leave;
}

bool KeepsPoint(std::int32_t points) { return points < kMaxPoints; }

bool CheckpointPassed(std::int32_t fact, std::int32_t was, std::int32_t phase) {
  return fact > was && phase == 2;
}

bool RouteLook(std::int32_t route, std::int32_t points, float routeAt, float now) {
  return route == 0 && points == 0 && now - routeAt >= kRouteEvery;
}

bool GoneQuiet(std::int32_t phase, std::uint32_t who, std::uint32_t you, bool out, bool finished,
               float heardAt, float now) {
  return phase == 2 && who != you && !IsNpc(who) && !out && !finished && now - heardAt > kQuiet;
}

bool InfoDue(float lastInfo, float now) { return now - lastInfo >= kInfoEvery; }

bool RaceOver(float endedAt, bool allDone, float now) {
  return endedAt > 0.0f && (allDone || now - endedAt > kOverAfter);
}

bool RewardFresh(std::int32_t phase, float endedAt, float now) {
  return phase == 2 || (phase == 3 && now - endedAt < kRewardFor);
}

bool RewardsChanged(std::int32_t which, std::int32_t current) {
  return which > 0 && which != current;
}

bool PaysJoiner(std::uint32_t who, std::uint32_t you, bool finished, std::int32_t place,
                std::int32_t firstNpc) {
  return who != you && !IsNpc(who) && finished && place < firstNpc;
}

bool OtherStarter(std::uint32_t starter, std::uint32_t heard) {
  return starter != 0 && starter != heard;
}

Info InfoStep(std::uint32_t starter, std::uint32_t player, std::uint32_t following,
              std::uint32_t race, std::uint32_t followingRace, std::int32_t phase) {
  if (starter != player || OtherStarter(following, starter))
    return Info::Ignore;
  if (following == starter && followingRace == race)
    return Info::Known;
  return InfoEnded(phase) ? Info::Ignore : Info::Fresh;
}

bool CountdownHeard(std::int32_t checkpoint, bool countdown) {
  return checkpoint == 1 && !countdown;
}

CarOut CarOutStep(bool inCar, std::int32_t phase, bool finished, float carOutSince, float now) {
  if (inCar || phase != 2 || finished)
    return CarOut::In;
  if (carOutSince == 0.0f)
    return CarOut::Since;
  return now - carOutSince > kCarOutFor ? CarOut::Left : CarOut::Waiting;
}

bool ProgressDue(std::int32_t checkpoint, std::int32_t before, bool finished, bool wasDone,
                 float lastProgress, float now) {
  return checkpoint != before || finished != wasDone || now - lastProgress >= kProgressEvery;
}

bool GoHeard(std::int32_t phase, std::int32_t before) { return phase == 2 && before != 2; }

std::int32_t GoFor(std::int32_t joined) {
  if (joined == 3)
    return 1;
  if (joined == 1 || joined == 2)
    return 2;
  return 0;
}

bool OwnPayDue(bool paid, std::int32_t joined) { return !paid && (joined == 3 || joined == 4); }

bool OwnWon(bool finished, std::int32_t place, std::int32_t npcFirst) {
  return finished && (npcFirst < kNoPlace ? place < npcFirst : place == 1);
}

bool StandingsShown(std::int32_t racers, float standingsAt, float now) {
  return racers > 1 && now - standingsAt < kShownFor && now >= standingsAt;
}

bool MayJoin(bool down, std::int32_t tier, bool seated) { return !down && tier < 3 && !seated; }

bool OursShown(std::int32_t phase, float standingsAt, float lastBoard) {
  return phase >= 1 && phase <= 3 && standingsAt == lastBoard;
}

std::int32_t RacerState(bool out, bool finished, float goAt) {
  if (out)
    return 0;
  if (finished && goAt > 0.0f)
    return 1;
  return 2;
}
} // namespace tandem::races
