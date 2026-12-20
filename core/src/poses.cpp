#include "tandem/poses.hpp"

#include <algorithm>

namespace tandem::poses {
Authored ForRig(std::uint64_t bodyRig, std::span<const std::uint64_t> rigs, bool read) {
  if (!read || bodyRig == 0)
    return Authored::Unread;
  if (std::ranges::find(rigs, bodyRig) != rigs.end())
    return Authored::ForBody;
  // No anim set at all is no animation for this body either.
  return Authored::FirstPersonOnly;
}

const char *Name(Authored authored) {
  switch (authored) {
  case Authored::Unknown:
    return "not read yet";
  case Authored::ForBody:
    return "authored for this body";
  case Authored::FirstPersonOnly:
    return "first person only";
  case Authored::Unread:
    return "unreadable";
  }
  return "?";
}

PoseVerdict PoseRule::Update(const PoseInput &in, std::uint64_t nowUs) {
  PoseVerdict now{};
  bool known = true;
  if (in.workspot && in.paired) {
    // Its half of a pair with an NPC: the pose stream, V's own body in it,
    // whatever its workspot authors (the other half is an NPC's, played
    // beside it on the game that runs the pair). No hold after it: the pair
    // ends standing or down, a pose the stream has.
    now.paired = true;
    m_held = false;
    m_last = now;
    return now;
  }
  if (in.workspot) {
    // A rig not known yet with nothing read: not read yet (the script
    // reads no workspot while it looks for the rig), not unreadable.
    const auto spot = in.rigKnown || in.spot == Authored::Unknown ? in.spot : Authored::Unread;
    switch (spot) {
    case Authored::ForBody:
      now.show = Show::Workspot;
      break;
    case Authored::FirstPersonOnly:
      now.firstPerson = true;
      break;
    case Authored::Unread:
      now.firstPerson = now.unread = true;
      break;
    case Authored::Unknown:
      known = false; // loading: what it was a moment ago
      break;
    }
  } else if (in.tier == 4 || in.sceneAnim) {
    // Tier4_FPPCinematic: the scene animates its first-person body, a
    // conversation's: the puppet idles on its own graph (the user,
    // 2026-11-28: "free, V shown idle"). A scene's animation of V at a
    // lower tier (its game's flag) is first person only as well (§13.183).
    now.show = Show::Idle;
    now.unplayable = in.tier == 4 && in.rigKnown && in.scene == Authored::ForBody;
  }
  if (!known) {
    now = m_last;
    now.watch = now.firstPerson && in.shared && in.spectate;
    m_last = now;
    return now;
  }
  if (now.firstPerson) {
    m_held = true;
    m_lastUs = nowUs;
  } else if (m_held && nowUs - m_lastUs < kPoseHoldUs) {
    // Held: still the first-person pose's, whatever comes next.
    now.firstPerson = true;
    now.unplayable = m_last.unplayable;
    now.unread = m_last.unread;
  } else {
    m_held = false;
  }
  if (now.firstPerson)
    now.show = Show::Hidden;
  now.watch = now.firstPerson && in.shared && in.spectate;
  m_last = now;
  return now;
}
} // namespace tandem::poses
