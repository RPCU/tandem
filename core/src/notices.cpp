// What may pop up on the player's screen, and when (tandem/notices.hpp; its
// doctests in tests/notices_test.cpp).

#include "tandem/notices.hpp"

#include <algorithm>
#include <array>

namespace tandem::notices {
namespace {
using enum Class;
constexpr bool kEach = true;
constexpr bool kStays = true;

// Every notice that may show, and the Quiet ones that end a family. A key
// without a row is Quiet: what the player sees for themselves (the party list, the
// hint bar, the game's phone, the picture), did themselves, or a technical
// detail (the status panel has it). tools/check-strings.py: each key exists,
// and is short enough to read at a glance.
constexpr auto kRules = std::to_array<Rule>({
    // ---- co-op cannot go on, or something would be lost ----
    {"Session-Ended", Now, "line", false, kStays},
    {"Session-Waiting", Now, "line"},
    {"Session-WaitingDown", Now, "line"},
    {"Session-BackWith", Glance, "line"},
    {"Session-HostFailed", Now, "line", false, kStays},
    {"Session-JoinGaveUp", Now, "line", false, kStays},
    {"Session-NoGameHasCode", Now, "line", false, kStays},
    {"Session-JoinRetrying", Glance, "line"},
    {"Session-OpeningFirst", Now, "arrival"},
    {"Session-OpeningGoesOn", Now, "arrival"},
    {"Session-IntroFirst", Now, "arrival"},
    {"Session-NeedsExpansion", Now, "off", false, kStays},
    {"Session-CoreOff", Now, "off", false, kStays},
    {"Degraded-CoreEnded", Now, "off", false, kStays},
    {"Session-NeedsRelay", Now, "line", false, kStays},
    {"", Now}, // the plugin's own sentence: a join refused, releases that differ
    {"Story-NotRestored", Now, "", false, kStays},
    {"Story-NoReturn", Now, "story"},
    {"Saves-Failed", Now, "save", false, kStays},
    {"Saves-WhenYouCan", Now, "save", false, kStays},
    {"Saves-NotRestored", Now, "restored", false, kStays},
    {"Saves-GuestFailed", Now, "save", false, kStays},
    {"Exit-NotSaved", Now, "save", false, kStays},
    {"Checkpoint-Failed", Now, "save", false, kStays},
    {"Trade-NotKept", Now, "cut trade"},
    {"Trade-LeftShort", Now, "cut trade", false, kStays},
    {"Trade-TheyShort", Now, "cut trade"},
    {"HostWorld-NewVUnsaved", Now, "save", false, kStays},
    {"HostWorld-SaveNow", Now, "save", false, kStays},
    {"HostWorld-Held", Now, "gains", false, kStays},
    {"HostWorld-HomePart", Now, "gains", false, kStays},
    {"HostWorld-HomeBooster", Now, "gains", false, kStays},
    {"HostWorld-HomeLost", Now, "line", false, kStays},
    {"HostWorld-HomeEnded", Now, "line", false, kStays},
    {"Revive-PlayerDown", Now, "life", kEach},
    {"Revive-PlayerOut", Quiet, "life", kEach},
    {"Revive-PlayerOutUp", Quiet, "life", kEach},
    {"Revive-PlayerUp", Quiet, "life", kEach},
    {"Revive-Out", Now, "ours"},
    {"Revive-OutAgain", Now, "ours"},
    {"Revive-WaitHost", Now, "ours"},
    {"Revive-BackBeside", Quiet, "ours"},
    {"Revive-BackInCar", Quiet, "ours"},
    {"Revive-AtPoint", Quiet, "ours"},
    {"Revive-StayedNear", Quiet, "ours"},
    {"Revive-AtRipperdoc", Glance, "ours"},
    {"Revive-RevivedBy", Glance, "ours"},
    {"Pause-By", Now, "pause"},

    // ---- needs a press ----
    {"Travel-Asks", Offer, "regroup"},
    {"Travel-FastTravelledTo", Offer, "regroup"},
    {"Travel-FastTravelled", Offer, "regroup"},
    {"Travel-Labelled", Offer, "regroup"},
    {"Travel-Scene", Offer, "regroup"},
    {"Travel-Taken", Offer, "regroup"},
    {"Travel-ShutIn", Offer, "regroup"},
    {"Transit-Leaving", Offer, "ride"},
    {"Activities-AsksSleep", Offer, "skip"},
    {"Activities-AsksWait", Offer, "skip"},
    {"Trade-Asks", Offer, "trade"},
    {"Saves-Offer", Offer, "home", false, kStays},
    {"Saves-OfferAlone", Offer, "home", false, kStays},

    // ---- worth a glance ----
    {"Session-PlayerJoined", Glance, "who", kEach},
    {"Session-PlayerLeft", Glance, "who", kEach},
    {"Session-PlayerAway", Glance, "who", kEach},
    {"Session-PlayerBack", Glance, "who", kEach},
    {"Session-Code", Glance, "code"},
    {"Session-CodeCopied", Glance, "code"},
    {"Session-NoCode", Glance, "code"},
    {"Session-Renamed", Glance},
    {"Session-JoinedApart", Glance, "arrival"},
    {"Session-JoinedOf", Quiet, "arrival"},
    {"HostWorld-In", Glance, "world"},
    {"HostWorld-Carried", Glance, "world"},
    {"HostWorld-Home", Glance, "line", false, kStays},
    {"HostWorld-HomeFrom", Glance, "line", false, kStays},
    {"HostWorld-Waiting", Glance, "gains"},
    {"Evening-Sum", Glance, "", false, kStays},
    {"Story-NoteAhead", Glance, "story"},
    {"Story-NoteEnding", Glance, "story"},
    {"Story-NoteBehind", Glance, "story"},
    {"Story-OnYourOwn", Glance, "gig"},
    {"Gig-OursWaits", Glance, "gig"},
    {"Gig-TheirsWaits", Glance, "gig"},
    {"Reward-Helped", Glance},
    {"Strand-Back", Glance},
    {"Gates-WatsonBehind", Glance, "gates"},
    {"Gates-WatsonBehindHost", Glance, "gates"},
    {"Gates-DogtownBehind", Glance, "gates"},
    {"Gates-DogtownBehindHost", Glance, "gates"},
    {"Gates-WatsonMet", Glance, "gates"},
    {"Gates-DogtownMet", Glance, "gates"},
    {"Prefabs-Missing", Glance},
    {"Phone-HostOnCall", Glance, "call"},
    {"Phone-Missed", Glance, "call"},
    {"Travel-OnTheWay", Glance, "invite"},
    {"Travel-Stays", Glance, "invite"},
    {"Travel-WaitedOut", Glance, "regroup"},
    {"Activities-MovedOn", Glance, "skip"},
    {"Activities-Slept", Glance, "skip"},
    {"Activities-Waited", Glance, "skip"},
    {"Activities-CannotSkip", Glance, "skip"},
    {"Optics-Watched", Glance, "optics"},
    {"Optics-WatchEnded", Quiet, "optics"},
    {"Race-Finished", Glance, "race"},
    {"Race-Abandoned", Glance, "race"},
    {"Garage-Kept", Glance},
    {"Trade-Done", Glance, "trade"},
    {"Trade-DoneLate", Glance, "trade"},

    // ---- why what the player just did had no effect ----
    {"Interact-HostOnly", Reply, "use"},
    {"Interact-Taken", Reply, "use"},
    {"Interact-TooFar", Reply, "use"},
    {"Interact-Missing", Reply, "use"},
    {"Interact-Busy", Reply, "use"},
    {"Turrets-Busy", Reply, "use"},
    {"Turrets-BusyCamera", Reply, "use"},
    {"Remote-CarBusy", Reply, "use"},
    {"Remote-CarTheirs", Reply, "use"},
    {"Breach-Already", Reply, "use"},
    {"Breach-AlreadyWorld", Reply, "use"},
    {"Loot-Taken", Reply, "use"},
    {"Loot-TakenBy", Reply, "use"},
    {"Lift-Waits", Reply, "use"},
    {"Seats-Full", Reply, "use"},
    {"Seats-StoryDrives", Reply, "use"},
    {"Seats-StoryFirst", Reply, "use"},
    {"Garage-LendLeft", Reply, "use"},
    {"Garage-LendAboard", Reply, "use"},
    {"Garage-LendKept", Reply, "use"},
    {"HostWorld-StorageLocked", Reply, "use"},
    {"HostWorld-StorageBefore", Reply, "use"},
    {"HostWorld-Storage", Reply, "use"},
    {"Contest-WatchOnly", Reply, "use"},
    {"Story-Busy", Reply, "use"},
    {"Dialogue-Suggested", Reply, "use"},
    {"Comms-OnlyShared", Reply, "use"},
    {"Comms-LinksOff", Reply, "use"},
    {"Follow-Failed", Reply, "use"},
    {"Phone-HostOnly", Reply, "phone"},
    {"Phone-HostAnswers", Reply, "phone"},
    {"Phone-HostOnlyDial", Reply, "phone"},
    {"Phone-Away", Reply, "phone"},
    {"Phone-AwayDial", Reply, "phone"},
    {"Phone-AwayReply", Reply, "phone"},
    {"Phone-Busy", Reply, "phone"},
    {"Phone-Unreachable", Reply, "phone"},
    {"Phone-NoAnswer", Reply, "phone"},
    {"Vendor-Dead", Reply, "use"},
    {"Vendor-NotNow", Reply, "use"},
    {"Vendor-NotHere", Reply, "use"},
    {"Vendor-Locked", Reply, "use"},
    {"Vendor-StoryHeld", Reply, "use"},
    {"Travel-InVehicle", Reply, "regroup"},
    {"Travel-GetUp", Reply, "regroup"},
    {"Travel-WaitVehicle", Reply, "regroup"},
    {"Travel-WaitScene", Reply, "regroup"},
    {"Transit-Full", Reply, "ride"},
    {"Transit-Following", Reply, "ride"},
    {"Activities-WaitingAll", Reply, "skip"},
    {"Activities-WaitingSleep", Reply, "skip"},
    {"Activities-WaitingWait", Reply, "skip"},
    {"Activities-WaitingFor", Reply, "skip"},
    {"Activities-SleepWith", Reply, "skip"},
    {"Activities-CantNow", Reply, "skip"},
    {"Activities-Declined", Reply, "skip"},
    {"Activities-NoAnswer", Reply, "skip"},
    {"Activities-Cancelled", Reply, "skip"},
    {"Activities-AlreadyAsking", Reply, "skip"},
    {"Activities-IsDown", Reply, "skip"},
    {"Activities-Bending", Reply, "skip"},
    {"Activities-Elsewhere", Reply, "skip"},
    {"Activities-Paused", Reply, "skip"},
    {"Activities-CantSkip", Reply, "skip"},
    {"Race-Grid", Reply, "race"},
    {"Race-Ready", Reply, "race"},
    {"Race-Go", Reply, "race"},
    {"Race-TooLate", Reply, "race"},
    {"Race-NoCar", Reply, "race"},
    {"Optics-Gone", Reply, "optics"},
    {"Optics-Silent", Reply, "optics"},
    {"Optics-NotLinked", Reply, "optics"},
    {"Optics-Elsewhere", Reply, "optics"},
    {"Optics-Far", Reply, "optics"},
    {"Optics-Busy", Reply, "optics"},
    {"Optics-Chained", Reply, "optics"},
    {"Exit-Saving", Reply, "save"},
    {"HostWorld-JoinSaving", Reply, "save"},
    {"HostWorld-NewVSaving", Reply, "save"},
    {"Saves-GuestCharacter", Reply, "save"},
    {"Saves-GuestJoinSaving", Reply, "save"},
    {"Saves-GuestNoRejoin", Reply, "save"},
    {"Saves-GuestBlocked", Reply, "save"},
    {"Trade-NotNow", Reply, "trade"},
    {"Trade-PriceMissing", Reply, "trade"},
    {"Trade-NoLonger", Reply, "trade"},
    {"Trade-Theirs", Reply, "trade"},
    {"Trade-NotForTrade", Reply, "trade"},
    {"Trade-Unknown", Reply, "trade"},
    {"Trade-OnTable", Reply, "trade"},
    {"Trade-TableFull", Reply, "trade"},
    {"Trade-Agreed", Reply, "trade"},
    {"Trade-YouHave", Reply, "trade"},
    {"Trade-Declined", Reply, "trade"},
    {"Trade-NoAnswer", Reply, "trade"},
    {"Trade-TooFar", Reply, "trade"},
    {"Trade-Combat", Reply, "trade"},
    {"Trade-Down", Reply, "trade"},
    {"Trade-Left", Reply, "trade"},
    {"Trade-Busy", Reply, "trade"},
    {"Trade-Refuses", Reply, "trade"},
    {"Trade-Cancelled", Reply, "trade"},
});

std::string_view FamilyOf(const Rule &rule) { return rule.family.empty() ? rule.key : rule.family; }

// Both of one family (and, kept for each player, about the same one).
bool Same(const Rule &a, std::string_view aboutA, const Rule &b, std::string_view aboutB) {
  return FamilyOf(a) == FamilyOf(b) && (!a.each || aboutA == aboutB);
}
} // namespace

std::span<const Rule> Rules() { return kRules; }

Rule RuleOf(std::string_view key) {
  const auto row = std::ranges::find(kRules, key, &Rule::key);
  return row != kRules.end() ? *row : Rule{.key = key};
}

std::uint32_t HeldBy(Class klass) {
  constexpr std::uint32_t dark = kCovered | kLoading;
  switch (klass) {
  case Glance:
  case Offer:
    return kTalks | kFilm | kFights | kMenu | dark;
  case Now:
    return kFilm | kMenu | dark;
  case Reply:
    return dark;
  case Quiet:
    break;
  }
  return ~0u;
}

bool Wanted(Class klass, std::int32_t level) {
  return klass >= (level >= 2 ? Offer : level == 1 ? Reply : Glance);
}

std::uint64_t ShowUs(Class klass, std::string_view text) {
  const std::uint64_t words = 1'500'000 + 50'000 * text.size();
  switch (klass) {
  case Glance:
    return std::clamp<std::uint64_t>(words, 3'000'000, 5'500'000);
  case Reply:
    return std::clamp<std::uint64_t>(words, 2'000'000, 4'000'000);
  default:
    return std::clamp<std::uint64_t>(words, 4'000'000, 7'000'000);
  }
}

std::uint64_t WaitUs(Class klass, float seconds) {
  switch (klass) {
  case Glance:
    return 45'000'000;
  case Reply:
    return 2'000'000;
  case Offer:
    return static_cast<std::uint64_t>(std::max(seconds, 1.0f) * 1'000'000.0f);
  default:
    return 600'000'000;
  }
}

std::uint64_t RepeatUs(Class klass) {
  switch (klass) {
  case Glance:
    return 120'000'000;
  case Reply:
    return 5'000'000;
  case Now:
    return 30'000'000;
  default:
    return 0;
  }
}

void Line::Show(std::uint64_t nowUs, const Notice &notice) {
  const auto rule = RuleOf(notice.key);
  Forget(rule, notice.about);
  if (m_said.size() >= 32)
    m_said.erase(m_said.begin());
  m_said.push_back({std::string(FamilyOf(rule)), notice.about, notice.key, notice.text, nowUs});
  m_on = notice;
  m_endOn = false;
  m_shownUs = nowUs;
  m_freeUs = nowUs + ShowUs(rule.klass, notice.text);
}

void Line::Forget(const Rule &rule, std::string_view about) {
  std::erase_if(m_said, [&](const Memory &said) {
    return said.family == FamilyOf(rule) && (!rule.each || said.about == about);
  });
}

Said Line::Push(std::uint64_t nowUs, Notice notice, std::int32_t level) {
  m_dropped.clear();
  notice.saidUs = nowUs;
  const auto rule = RuleOf(notice.key);
  // The others of its family are past, whatever becomes of this one.
  std::erase_if(m_waiting, [&](const Notice &waiting) {
    return Same(rule, notice.about, RuleOf(waiting.key), waiting.about);
  });
  if (!Wanted(rule.klass, level) || rule.klass == Quiet) {
    if (m_on && Same(rule, notice.about, RuleOf(m_on->key), m_on->about))
      m_endOn = true;
    if (!rule.family.empty())
      Forget(rule, notice.about);
    return rule.klass == Quiet ? Said::Quiet : Said::Hidden;
  }
  for (const auto &said : m_said)
    if (said.family == FamilyOf(rule) && said.key == notice.key && said.about == notice.about &&
        nowUs - std::min(nowUs, said.atUs) < RepeatUs(rule.klass) &&
        // (a reply's other words answer another act)
        (rule.klass != Reply || said.text == notice.text))
      return Said::Repeat;
  if (rule.klass == Reply && !(m_everNext && nowUs - std::min(nowUs, m_nextUs) <= kTickGapUs)) {
    Show(nowUs, notice);
    return Said::Now;
  }
  m_waiting.push_back(std::move(notice));
  if (m_waiting.size() > kMost) {
    const auto least = std::ranges::min_element(
        m_waiting, {}, [](const Notice &waiting) { return RuleOf(waiting.key).klass; });
    m_dropped.push_back(least->key);
    m_waiting.erase(least);
  }
  return Said::Waits;
}

Shown Line::Next(std::uint64_t nowUs, std::uint32_t session, std::uint32_t holds) {
  m_nextUs = nowUs;
  m_everNext = true;
  m_dropped.clear();
  if ((holds & HeldBy(Glance)) != 0) {
    m_heldUs = nowUs;
    m_everHeld = true;
  }
  // True no more: another session's, or a load between.
  const auto over = [&](const Notice &notice) {
    return !RuleOf(notice.key).stays &&
           ((holds & kLoading) != 0 || (notice.session != 0 && notice.session != session));
  };
  std::erase_if(m_waiting, [&](const Notice &waiting) {
    const bool past = over(waiting) || nowUs - std::min(nowUs, waiting.saidUs) >
                                           WaitUs(RuleOf(waiting.key).klass, waiting.seconds);
    if (past)
      m_dropped.push_back(waiting.key);
    return past;
  });
  Shown shown;
  if (m_on && nowUs >= m_freeUs) {
    m_on.reset();
  } else if (m_on && (m_endOn || over(*m_on))) {
    shown.gone = true;
    m_on.reset();
    m_freeUs = nowUs;
  }
  m_endOn = false;

  const bool calm = !m_everHeld || nowUs - m_heldUs >= kCalmUs;
  auto best = m_waiting.end();
  for (auto it = m_waiting.begin(); it != m_waiting.end(); ++it) {
    const auto klass = RuleOf(it->key).klass;
    if ((holds & HeldBy(klass)) != 0 || ((klass == Glance || klass == Offer) && !calm))
      continue;
    if (best == m_waiting.end() || klass > RuleOf(best->key).klass)
      best = it;
  }
  if (best == m_waiting.end())
    return shown;
  const auto rule = RuleOf(best->key);
  if (m_on) {
    const auto on = RuleOf(m_on->key);
    const bool newer = Same(rule, best->about, on, m_on->about);
    const bool takes = newer || rule.klass > on.klass || (rule.klass == Reply && on.klass != Now);
    if (!takes)
      return shown;
    shown.gone = true;
    Notice notice = std::move(*best);
    m_waiting.erase(best);
    if (!newer && on.klass != Reply && nowUs - m_shownUs < kSeenUs)
      m_waiting.push_front(*m_on);
    shown.what = std::move(notice);
  } else {
    // A breath between two (m_freeUs 0: none yet).
    if (m_freeUs != 0 && rule.klass != Reply &&
        nowUs < m_freeUs + (rule.klass == Glance ? kGlanceGapUs : kGapUs))
      return shown;
    shown.what = std::move(*best);
    m_waiting.erase(best);
  }
  Show(nowUs, shown.what);
  shown.has = true;
  shown.sound = rule.klass == Offer;
  shown.seconds = static_cast<float>(m_freeUs - nowUs) / 1'000'000.0f;
  return shown;
}

void Line::End(std::string_view family) {
  const auto ends = [&](const Notice &notice) {
    const auto rule = RuleOf(notice.key);
    return FamilyOf(rule) == family && rule.klass >= Offer;
  };
  std::erase_if(m_waiting, ends);
  if (m_on && ends(*m_on))
    m_endOn = true;
}

bool Line::Idle(std::uint64_t nowUs) {
  if (!m_waiting.empty() || m_on)
    return false;
  m_nextUs = nowUs;
  m_everNext = true;
  return true;
}

void Line::Clear() {
  m_waiting.clear();
  m_on.reset();
  m_endOn = m_everHeld = false;
  m_shownUs = m_freeUs = m_heldUs = 0;
  m_said.clear();
  m_dropped.clear();
}

bool Sign::Up(std::uint64_t nowUs, bool on) {
  if (on != m_on) {
    m_on = on;
    m_sinceUs = nowUs;
  }
  const bool steady = nowUs - std::min(nowUs, m_sinceUs) >= (on ? m_afterUs : m_leaveUs);
  if (!on && steady) {
    m_up = false;
    m_told = false;
  }
  if (on && steady && !m_up && !m_told && (!m_ever || nowUs - m_upUs >= m_againUs)) {
    m_up = m_told = m_ever = true;
    m_upUs = nowUs;
  }
  if (m_up && m_forUs != 0 && nowUs - m_upUs >= m_forUs)
    m_up = false;
  return m_up;
}

void Sign::Reset() {
  m_sinceUs = m_upUs = 0;
  m_on = m_up = m_told = m_ever = false;
}

bool Cards::Due(std::uint64_t nowUs, std::string_view key) {
  for (auto &[shown, at] : m_shown)
    if (shown == key) {
      if (nowUs - std::min(nowUs, at) < kCardUs)
        return false;
      at = nowUs;
      return true;
    }
  m_shown.emplace_back(key, nowUs);
  return true;
}
} // namespace tandem::notices
