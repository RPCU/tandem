#include "tandem/progress.hpp"

#include <algorithm>
#include <cmath>
#include <numeric>

namespace tandem::progress {
std::uint8_t MeanLevel(std::span<const std::uint8_t> levels) {
  if (levels.empty())
    return 0;
  const auto sum = std::accumulate(levels.begin(), levels.end(), std::uint32_t{0});
  const auto count = static_cast<std::uint32_t>(levels.size());
  return static_cast<std::uint8_t>((2 * sum + count) / (2 * count));
}

std::uint8_t SessionLevelOf(std::span<const std::uint8_t> levels, std::uint8_t gap) {
  const auto mean = MeanLevel(levels);
  if (levels.empty() || gap == 0)
    return mean;
  const auto lowest = *std::ranges::min_element(levels);
  return static_cast<std::uint8_t>(std::min<unsigned>(mean, unsigned{lowest} + gap));
}

float NpcShift(const NpcScale &npc) {
  if (npc.sessionLevel <= 0.f || npc.hostLevel <= 0.f || npc.fixed)
    return 0.f;
  const bool curve = npc.curveAtHost >= 0.f && npc.curveAtSession >= 0.f;
  const float wanted =
      curve ? npc.curveAtSession - npc.curveAtHost : npc.sessionLevel - npc.hostLevel;
  // Its level without us. One the game put outside the range stays there.
  const float own = npc.level - npc.applied;
  const float top = std::max(npc.maxLevel, 1.f);
  if (own < 1.f || own > top)
    return 0.f;
  const float shift = std::clamp(own + wanted, 1.f, top) - own;
  return std::fabs(shift) < 0.01f ? 0.f : shift;
}

bool SaysNpcLevel(float level) {
  return std::isfinite(level) && level >= 1.f && level <= float{proto::kMaxLevel};
}

float ProxyShift(float level, float applied, float hostNpcLevel) {
  if (hostNpcLevel <= 0.f)
    return 0.f; // not told yet: as our game made it
  const float shift = hostNpcLevel - (level - applied);
  return std::fabs(shift) < 0.01f ? 0.f : shift;
}

float ProxyHealthFit(float ownerHealth, float health, float scaled, float fit) {
  if (!(ownerHealth > 0.f) || !(health > 0.f) || !(scaled > 0.f) || !(fit > 0.f) ||
      !std::isfinite(ownerHealth) || !std::isfinite(health))
    return 1.f; // not said, or nothing to read: as our game made it
  const float own = health / (scaled * fit);
  const float wanted = std::clamp(ownerHealth / own, 1.f / 16.f, 16.f);
  // Within 0.5 % of what it carries (or of none): no change.
  if (std::fabs(wanted - fit) <= 0.005f * fit)
    return fit;
  return std::fabs(wanted - 1.f) <= 0.005f ? 1.f : wanted;
}

float ProxyStatFit(float owner, float total, float applied) {
  if (!std::isfinite(owner) || !std::isfinite(total) || !std::isfinite(applied))
    return applied; // nothing to read: as it is
  const float wanted = owner - (total - applied);
  if (std::fabs(wanted - applied) <= 0.005f)
    return applied;
  return std::fabs(wanted) <= 0.005f ? 0.f : wanted;
}

std::string LeftNames(std::uint32_t left) {
  constexpr const char *names[] = {"story", "difficulty", "bodies", "levels",
                                   "holds", "world",      "down",   "session state"};
  std::string out;
  for (std::size_t bit = 0; bit < std::size(names); ++bit)
    if (left & (1u << bit)) {
      if (!out.empty())
        out += ", ";
      out += names[bit];
    }
  if (left >> std::size(names))
    out += out.empty() ? "other" : ", other";
  return out;
}

bool Leave::Locked() const {
  return m_step == LeaveStep::Session || m_step == LeaveStep::Cleaning ||
         m_step == LeaveStep::Dirty || (m_mode == LeaveMode::Home && m_step == LeaveStep::Loading);
}

bool WritesNow(double since, double sinceMoved, double sinceGain) {
  if (sinceGain < since && since >= kGainWriteEvery && sinceMoved >= kPackSettle)
    return true;
  return since >= 5.0 && (sinceMoved >= kPackSettle || since >= 5.0 + kPackWriteBy);
}

LeaveAction Leave::Tick(const LeaveInput &input) {
  // The load is on its way: nothing else is ours to decide (Reset follows).
  // Home after an exit or a checkpoint loads nothing: a session again is
  // a session (the checkpoint's join).
  if (m_step == LeaveStep::Loading && !(m_mode == LeaveMode::Home && input.session))
    return LeaveAction::None;
  if (input.session) {
    // In a session (again): whatever was under way is dropped. A save
    // already asked for is the game's own, of a clean world.
    m_step = LeaveStep::Session;
    m_save = false;
    m_packSince = -1.0;
    return LeaveAction::None;
  }
  switch (m_step) {
  case LeaveStep::Solo:
    // The pause menu's Exit after a session that wrote nothing (`stay`, or
    // a save that failed): the save it still owes, now.
    if (input.save && m_owed) {
      m_step = LeaveStep::Waiting;
      m_since = input.now;
      m_save = true;
      m_chosen = false;
    }
    return LeaveAction::None;
  case LeaveStep::Dirty:
  case LeaveStep::Loading:
    return LeaveAction::None;
  case LeaveStep::Session:
    if (m_mode == LeaveMode::Home) {
      // Nothing of this world may be saved: home by our own save at once,
      // or (an exit, a checkpoint) by the record alone, at the next load. Our
      // V is read as it goes: not in the frames after its pack changed.
      if (input.settling) {
        if (m_packSince < 0.0)
          m_packSince = input.now;
        if (input.now - m_packSince < kLeavePackBy)
          return LeaveAction::None;
      }
      m_packSince = -1.0;
      m_step = LeaveStep::Loading;
      m_owed = false;
      return input.save ? LeaveAction::Saved : LeaveAction::Load;
    }
    m_step = LeaveStep::Cleaning;
    m_since = input.now;
    m_chosen = input.chosen;
    m_save = input.save;
    m_owed = true;
    return LeaveAction::None;
  case LeaveStep::Cleaning:
    m_chosen = m_chosen || input.chosen;
    m_save = m_save || input.save;
    if (input.now - m_since < kLeaveSettle)
      return LeaveAction::None;
    if (input.left != 0) {
      if (input.joining) // its time begins once the join is in, or given up
        m_since = input.now;
      if (input.now - m_since < kLeaveCleanBy)
        return LeaveAction::None;
      m_step = LeaveStep::Dirty;
      return LeaveAction::Dirty;
    }
    if (m_mode == LeaveMode::Stay && !m_save) {
      m_step = LeaveStep::Solo;
    } else {
      m_step = LeaveStep::Waiting;
      m_since = input.now;
    }
    return LeaveAction::Clean;
  case LeaveStep::Waiting:
    if (input.save && !m_save) {
      // Asked while the game kept us waiting: the shorter wait, from now.
      m_save = true;
      m_since = input.now;
    }
    // Something of the session came back (a late event): not a save.
    if (input.left != 0) {
      m_step = LeaveStep::Cleaning;
      m_since = input.now;
      return LeaveAction::None;
    }
    if (input.blocked) {
      if (input.now - m_since < (m_save ? kLeaveSaveSoonBy : kLeaveSaveBy))
        return LeaveAction::None;
      m_step = LeaveStep::Solo;
      return LeaveAction::GaveUp;
    }
    m_step = LeaveStep::Saving;
    m_since = input.now;
    return LeaveAction::Save;
  case LeaveStep::Saving:
    if (input.saved > 0) {
      m_owed = false;
      // Never a load before an exit or a rejoin: the save is all they need.
      if (m_mode == LeaveMode::Reload && m_chosen && !m_save && !input.hosting) {
        m_step = LeaveStep::Loading;
        return LeaveAction::Load;
      }
      m_step = LeaveStep::Solo;
      return LeaveAction::Saved;
    }
    if (input.saved < 0 || input.now - m_since >= kLeaveSavedBy) {
      m_step = LeaveStep::Solo;
      return LeaveAction::SaveFailed;
    }
    return LeaveAction::None;
  }
  return LeaveAction::None;
}

const char *NameOf(LeaveMode mode) {
  constexpr const char *names[] = {"stay", "save", "reload", "home"};
  return names[static_cast<std::size_t>(mode)];
}

void Home::Loaded(double now) {
  m_step = HomeStep::Settling;
  m_since = now;
  m_overlay = false;
  m_asked = false;
}

HomeAction Home::Tick(const HomeInput &input) {
  if (input.session) {
    switch (m_step) {
    case HomeStep::Session:
      return HomeAction::None;
    case HomeStep::Settling:
      // A session begun as the world loads (a join of the co-op menu, a
      // game started again after a crash): a record waiting for this V is
      // given first, so the session is played with what it earned; the
      // host's world waits for it. Nothing waiting: the session at once.
      if (!input.pending)
        break;
      if (!input.playing) {
        m_since = input.now;
        return HomeAction::None;
      }
      if (input.now - m_since < kHomeSettle)
        return HomeAction::None;
      if (input.matches) {
        m_step = HomeStep::Giving;
        return HomeAction::Give;
      }
      if (input.now - m_since < kHomeHeldAfter)
        return HomeAction::None;
      // Another V's: it waits on; the session next tick.
      m_step = HomeStep::Held;
      return HomeAction::Held;
    case HomeStep::Giving:
      // Given: no save here (the session's lock is on, and a join's save
      // is a world before its session); the session's record goes on with
      // the one given (vrecord::Begin), home by the same save.
      if (!input.given)
        return HomeAction::None;
      break;
    case HomeStep::JoinSaving:
      if (input.saved > 0) {
        m_step = HomeStep::Session;
        m_overlay = true;
        return HomeAction::Overlay;
      }
      if (input.saved < 0 || input.now - m_since >= kHomeSavedBy) {
        m_step = HomeStep::Session;
        m_overlay = false;
        return HomeAction::NoOverlay;
      }
      return HomeAction::None;
    default:
      break;
    }
    // A session began: our own world goes to disk first, unless it was
    // loaded for this join (that save is this world). A record still
    // waiting stays on disk: it is another V's, for its save.
    if (input.loadedForJoin) {
      m_step = HomeStep::Session;
      m_overlay = true;
      return HomeAction::Overlay;
    }
    m_step = HomeStep::JoinSaving;
    m_since = input.now;
    return HomeAction::JoinSave;
  }
  switch (m_step) {
  case HomeStep::JoinSaving:
  case HomeStep::Session:
    // Out (Leave's Home mode loads our save; Loaded follows).
    m_step = HomeStep::Idle;
    m_overlay = false;
    return HomeAction::None;
  case HomeStep::Idle:
  case HomeStep::Held:
    return HomeAction::None;
  case HomeStep::Settling:
    if (!input.playing) {
      m_since = input.now;
      return HomeAction::None;
    }
    if (input.now - m_since < kHomeSettle)
      return HomeAction::None;
    if (!input.pending) {
      m_step = HomeStep::Idle;
      return HomeAction::None;
    }
    if (!input.matches) {
      if (input.now - m_since < kHomeHeldAfter)
        return HomeAction::None;
      m_step = HomeStep::Held;
      return HomeAction::Held;
    }
    m_step = HomeStep::Giving;
    return HomeAction::Give;
  case HomeStep::Giving:
    if (!input.given)
      return HomeAction::None;
    m_step = HomeStep::Saving;
    m_since = input.now;
    m_asked = false;
    return HomeAction::None;
  case HomeStep::Saving:
    if (!m_asked) {
      if (input.blocked) {
        if (input.now - m_since < kHomeSaveBy)
          return HomeAction::None;
        m_step = HomeStep::Idle;
        return HomeAction::SaveFailed;
      }
      m_asked = true;
      m_since = input.now;
      return HomeAction::Save;
    }
    if (input.saved > 0) {
      m_step = HomeStep::Idle;
      return HomeAction::Applied;
    }
    if (input.saved < 0 || input.now - m_since >= kHomeSavedBy) {
      m_step = HomeStep::Idle;
      return HomeAction::SaveFailed;
    }
    return HomeAction::None;
  }
  return HomeAction::None;
}

const char *NameOf(HomeStep step) {
  constexpr const char *names[] = {"idle",   "join-saving", "session", "settling",
                                   "giving", "saving",      "held"};
  return names[static_cast<std::size_t>(step)];
}

const char *NameOf(LeaveStep step) {
  constexpr const char *names[] = {"solo",   "session", "cleaning", "waiting",
                                   "saving", "loading", "dirty"};
  return names[static_cast<std::size_t>(step)];
}

const char *NameOf(LeaveAction action) {
  constexpr const char *names[] = {"none", "clean",       "save",    "saved",
                                   "load", "save failed", "gave up", "dirty"};
  return names[static_cast<std::size_t>(action)];
}

bool SavingLocked(bool pilot, bool leftDown, bool down, bool inGame, std::uint32_t you, bool host,
                  bool cleaning, bool followsHost) {
  if (pilot || leftDown || down)
    return true;
  if (inGame && you != 0 && !host)
    return true;
  return cleaning || followsHost;
}

std::uint32_t LeftOver(std::uint32_t story, bool followsHost, std::int32_t puppets,
                       std::int32_t leaving, std::int32_t npcs, std::int32_t levels,
                       std::int32_t scaling, bool borrowed, bool quiet, bool leftDown, bool down,
                       bool hosting, std::int32_t leavingBefore) {
  if (hosting) {
    puppets = npcs = levels = scaling = 0;
    leaving = leavingBefore;
    borrowed = quiet = down = false;
  }
  std::uint32_t left = story;
  if (followsHost)
    left += kLeftDifficulty;
  if (puppets > 0 || leaving > 0 || npcs > 0)
    left += kLeftBodies;
  if (levels > 0 || scaling > 0)
    left += kLeftLevels;
  if (borrowed || quiet)
    left += kLeftWorld;
  if (leftDown || down)
    left += kLeftDown;
  return left;
}

Blocker SaveBlocker(bool dirty, bool leftDown, bool down, bool pilot,
                    std::span<const std::string_view> locks) {
  if (dirty)
    return Blocker::Dirty;
  if (leftDown || down)
    return Blocker::Down;
  if (pilot)
    return Blocker::Other;
  Blocker why = Blocker::None;
  for (const auto reason : locks) {
    if (reason == "Combat")
      return Blocker::Combat;
    if (reason == "Scene" || reason == "Quest" || reason == "Tier")
      why = Blocker::Scene;
    else if (reason != "Script" && reason != "Nothing" && why == Blocker::None)
      why = Blocker::Other;
  }
  return why;
}

bool LockLasts(std::string_view reason) {
  constexpr std::string_view passing[] = {"Nothing",       "Script",
                                          "LoadingScreen", "PlayerStateMachine",
                                          "PlayerState",   "PlayerOnMovingPlatform"};
  return std::ranges::find(passing, reason) == std::end(passing);
}

JoinHold JoinHoldOf(const JoinHoldInput &input) {
  const bool lasting = input.session || (input.lasting && input.sinceLoad >= kJustLoaded);
  const bool home = input.home == HomeStep::Giving || input.home == HomeStep::Saving ||
                    (input.home == HomeStep::Settling && input.pending);
  // (Given, its save held by a fight: the record stays on disk until a save
  // has it, and the join has no save of its own to hope for either.)
  if (home && input.waited < kJoinHomeBy && !(lasting && input.home == HomeStep::Saving))
    return JoinHold::Wait;
  if (!input.blocked && !home)
    return JoinHold::Save;
  if (!home && !lasting && input.waited < kJoinHomeBy &&
      (input.waited < kJoinLockBy || input.sinceLoad < kJustLoaded))
    return JoinHold::Wait;
  return JoinHold::Without;
}

bool ExitOwes(bool guest, LeaveStep step, bool owed) {
  return guest || step == LeaveStep::Cleaning || step == LeaveStep::Waiting ||
         step == LeaveStep::Saving || step == LeaveStep::Dirty || owed;
}

bool OfferEnds(bool offering, bool guest, float now, float until) {
  return offering && (guest || now > until);
}

bool SessionAgain(bool guest, LeaveStep step) { return guest && step != LeaveStep::Session; }

bool SavesIdle(bool guest, LeaveStep step, std::int32_t exit) {
  return !guest &&
         (step == LeaveStep::Solo || step == LeaveStep::Loading || step == LeaveStep::Dirty) &&
         exit == 0;
}

bool SayLeft(std::uint32_t left, std::uint32_t before, bool said) {
  return left != before || !said;
}

bool AsksGameLocks(bool guest, LeaveStep step) { return !guest && step == LeaveStep::Waiting; }

bool OffersSave(bool wanted, LeaveMode mode) { return !wanted && mode == LeaveMode::Stay; }

bool OwnBagsReal(bool given, std::string_view givenFile, std::string_view inForce) {
  return given && !inForce.empty() && givenFile == inForce;
}

bool OwnSaveOnDisk(bool savesOn, std::int32_t joinSaved, bool heldEarly, bool loadedInSession,
                   bool checkpoint) {
  return !savesOn || joinSaved > 0 || ((heldEarly || loadedInSession) && checkpoint);
}

LeaveNotice NoticeOf(LeaveAction action, bool wanted, std::uint32_t left) {
  switch (action) {
  case LeaveAction::SaveFailed:
    return wanted ? LeaveNotice::None : LeaveNotice::Failed;
  case LeaveAction::GaveUp:
    return wanted ? LeaveNotice::None : LeaveNotice::WhenYouCan;
  case LeaveAction::Dirty:
    return left != kLeftStory ? LeaveNotice::NotRestored : LeaveNotice::None;
  default:
    return LeaveNotice::None;
  }
}

bool CheckpointDue(std::int32_t minutes, bool underway, LeaveStep step, bool guest, float now,
                   float at) {
  if (minutes <= 0 || underway || step != LeaveStep::Session || !guest)
    return false;
  return !(now - at < static_cast<float>(minutes) * 60.0f);
}

bool SaveIsOurs(std::uint32_t you, bool host) { return you != 0 && !host; }

GuestSave GuestSaveOf(bool guest, bool overlay, HomeStep home, bool underway, bool rejoinable,
                      bool blocked) {
  if (!guest)
    return GuestSave::Game;
  if (underway)
    return GuestSave::Underway;
  // The host's world is in memory only: the record is our V's save, and the
  // join's save stays our world's.
  if (overlay)
    return GuestSave::Character;
  // The overlay waits for that save's word: it is our world's save already.
  // Or for a record waiting for this V, given before the host's world (a
  // session begun as the world loads): a moment, never a leave to save.
  if (home == HomeStep::JoinSaving || home == HomeStep::Settling || home == HomeStep::Giving)
    return GuestSave::JoinSaving;
  if (!rejoinable)
    return GuestSave::NoRejoin;
  if (blocked)
    return GuestSave::Blocked;
  return GuestSave::Checkpoint;
}

const char *NameOf(GuestSave save) {
  constexpr const char *names[] = {"game",     "character", "checkpoint", "join saving",
                                   "underway", "no rejoin", "blocked"};
  return names[static_cast<std::size_t>(save)];
}
} // namespace tandem::progress
