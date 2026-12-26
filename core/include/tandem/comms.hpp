#pragma once

// Players coordinating (docs/architecture/comms.md): pings, the link that
// shares scans and Ping-quickhack reveals, waypoints. What the games decide
// about them, apart from the engine: the sender's rate and its ping toggles
// (Pinger), what a receiver shows and for how long (Board, TagLedger), who
// is linked with whom (Links). The plugin runs these on its game thread; the
// endpoint uses Limiter and Linked to relay.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <vector>

namespace tandem::comms {
// A token bucket: `burst` at once, then `perSecond`.
class Limiter {
public:
  Limiter(double burst, double perSecond) : m_tokens(burst), m_burst(burst), m_rate(perSecond) {}
  // Takes a token if there is one.
  bool Allow(std::uint64_t nowUs);

private:
  double m_tokens, m_burst, m_rate;
  std::uint64_t m_lastUs{};
};

// The sender's rate (a ping key held down or mashed), and the host's for
// each guest (a game that does not hold to its own: modded, or a bug).
inline constexpr double kPingBurst = 3, kPingsPerSecond = 0.5;
inline constexpr double kHostMarkBurst = 6, kHostMarksPerSecond = 1;
inline constexpr double kHostTagBurst = 12, kHostTagsPerSecond = 4;
// Marks one player has on show at once: a fourth replaces its oldest.
inline constexpr std::size_t kMarksPerPlayer = 3;
// How long a mark of that kind shows when its sender did not say (0), and
// the bounds of what it may say.
std::uint8_t LifeOf(proto::MarkKind kind, std::uint8_t asked);
inline constexpr std::uint8_t kMinMarkSeconds = 3, kMaxMarkSeconds = 60;

// The same thing: the same target, or two places within `metres` (neither
// with a target).
bool SameThing(const proto::Mark &a, const proto::Mark &b, float metres = 2.f);

// Our own pings. A press marks what we look at; a second press on the same
// thing soon after (kDangerWindowUs) turns that mark into a Danger (same id:
// it replaces the first); a press on what one of our live marks shows, later,
// withdraws it. Rate-limited; the upgrade and the withdrawal are not counted.
class Pinger {
public:
  static constexpr std::uint64_t kDangerWindowUs = 1'500'000;
  Pinger() : m_limiter(kPingBurst, kPingsPerSecond) {}
  // The Mark to send, or nullopt (too fast). `kind` None is refused.
  std::optional<proto::Mark> Ping(proto::MarkKind kind, const proto::TargetRef &target,
                                  const proto::Vec3 &position, std::uint64_t nowUs);
  // Withdraw our mark `id` (nullopt: none such alive).
  std::optional<proto::Mark> Withdraw(std::uint32_t id, std::uint64_t nowUs);
  // Our team target (the "Mark target" quickhack): a new one replaces our
  // last (receivers do the same: one per sender), the same target again
  // takes it back. Rate-limited with the pings, not counted in their cap.
  std::optional<proto::Mark> Target(const proto::TargetRef &target, const proto::Vec3 &position,
                                    std::uint64_t nowUs);
  // Take our team target back (it died, was destroyed); nullopt: none.
  std::optional<proto::Mark> ClearTarget(std::uint64_t nowUs);
  // Our marks alive now.
  std::vector<proto::Mark> Alive(std::uint64_t nowUs) const;
  void Clear() { m_live.clear(); }

private:
  struct Live {
    proto::Mark mark;
    std::uint64_t sentUs{}, untilUs{};
  };
  void Prune(std::uint64_t nowUs);
  Limiter m_limiter;
  std::uint32_t m_next{};
  std::vector<Live> m_live;
};

// What a receiver changes on screen: show a mark (new), hide one (withdrawn,
// expired, replaced, its sender gone). A replacement is a Hide then a Show.
struct Change {
  enum class Kind { Show, Hide, Answer };
  Kind kind{};
  proto::Mark mark;
  // Answer: who answered `mark` last (none: nobody any more).
  proto::PlayerId by{};
  // Show: a mark known already, on its own again: no sound.
  bool quiet{};
};

// A receiver's marks on show. A sender's team target (MarkKind::Target)
// replaces its last one and is not counted in its kMarksPerPlayer; pings and
// team targets never replace each other.
//
// An answer: a player who pings what another player's mark shows (SameThing)
// says "on it". Their ping is not a second mark but a word on the first one,
// until they take it back; pressed twice it is a danger, a mark of its own.
// The first mark gone, theirs shows for what is left of it. A receiver's
// rule: a game without it shows both marks, and nothing on the wire differs.
class Board {
public:
  // Two pings of one thing this close crossed on the way: nobody looks, aims
  // and answers a ping so soon after seeing it.
  static constexpr std::uint64_t kCrossingUs = 400'000;
  std::vector<Change> Add(const proto::Mark &mark, std::uint64_t nowUs);
  std::vector<Change> Expire(std::uint64_t nowUs);
  // Its sender left (or vanished), or the session ended.
  std::vector<Change> Forget(proto::PlayerId player, std::uint64_t nowUs);
  std::vector<Change> Clear();
  std::size_t Size() const { return m_shown.size(); }

private:
  struct Shown {
    proto::Mark mark;
    std::uint64_t sinceUs{}, untilUs{};
    std::vector<Shown> answers; // the others' pings of it, the last one last
  };
  using Marks = std::vector<Shown>;
  Marks::iterator Hide(Marks::iterator it, std::vector<Change> &out, Marks &orphans);
  // `from`'s answers off (its mark `id` alone, or every one).
  void DropAnswers(proto::PlayerId from, std::optional<std::uint32_t> id, std::vector<Change> &out);
  // Answers whose mark went: shown for what is left of them.
  void Release(Marks orphans, std::uint64_t nowUs, std::vector<Change> &out);
  Marks m_shown;
};

// Whom a link consent lets in (null: no consent given).
bool Consents(const proto::Link *link, proto::PlayerId other);
// a and b each consent to the other.
bool Linked(const std::map<proto::PlayerId, proto::Link> &links, proto::PlayerId a,
            proto::PlayerId b);
// `own` with `other` let in (on) or left out.
proto::Link WithConsent(proto::Link own, proto::PlayerId other, bool on);
// `own` back to its default for `other`, who left: player ids are reused
// (2..kMaxPlayerId), and a consent kept for a player who left went to the
// next one given that id (asked, or linked, at its join: phone-ring,
// 2026-11-29).
proto::Link Forgotten(proto::Link own, proto::PlayerId other);

// Between us and another player: neither consents; we do (we asked, they
// have not answered); they do (they ask us); both.
enum class LinkState : std::uint8_t { None = 0, Asking = 1, Offered = 2, Linked = 3 };
struct LinkChange {
  proto::PlayerId player{};
  LinkState before{}, after{};
};

// Our game's view of the links: ours and the others' consents.
class Links {
public:
  // Our own consent changed / another player's arrived. The changes it makes
  // to our state with each player we know of.
  std::vector<LinkChange> SetOwn(const proto::Link &own);
  std::vector<LinkChange> Note(const proto::Link &theirs);
  // A player we know of (joined); one gone.
  std::vector<LinkChange> Join(proto::PlayerId player);
  std::vector<LinkChange> Forget(proto::PlayerId player);
  void Clear();
  void SetYou(proto::PlayerId you) { m_you = you; }
  LinkState StateOf(proto::PlayerId player) const;
  bool LinkedWith(proto::PlayerId player) const { return StateOf(player) == LinkState::Linked; }
  const proto::Link &Own() const { return m_own; }
  const std::set<proto::PlayerId> &Players() const { return m_players; }

private:
  std::map<proto::PlayerId, LinkState> Snapshot() const;
  std::vector<LinkChange> Diff(const std::map<proto::PlayerId, LinkState> &before) const;
  proto::PlayerId m_you{};
  proto::Link m_own;
  std::map<proto::PlayerId, proto::Link> m_theirs;
  std::set<proto::PlayerId> m_players;
};

// What a receiver outlines for the others (tags and reveals of linked
// players). Several senders can hold one target: it goes when the last does.
struct TagChange {
  bool on{};
  proto::TagReason reason{};
  proto::TargetRef target;
  float seconds{}; // on, Reveal: how long it lasts (0: until off)
};

class TagLedger {
public:
  static constexpr std::size_t kMaxHeld = 64;
  static constexpr std::uint8_t kMaxRevealSeconds = 60;
  std::vector<TagChange> Apply(const proto::Tag &tag, std::uint64_t nowUs);
  std::vector<TagChange> Expire(std::uint64_t nowUs);
  // Its sender left, or is no longer linked with us.
  std::vector<TagChange> Forget(proto::PlayerId player);
  std::vector<TagChange> Clear();
  std::size_t Size() const { return m_held.size(); }

private:
  struct Key {
    proto::TagReason reason{};
    proto::TargetRef target;
    auto operator<=>(const Key &other) const {
      if (reason != other.reason)
        return reason <=> other.reason;
      if (target.kind != other.target.kind)
        return target.kind <=> other.target.kind;
      return target.id <=> other.target.id;
    }
    bool operator==(const Key &) const = default;
  };
  // Who holds each target, until when (0: until off).
  std::map<Key, std::map<proto::PlayerId, std::uint64_t>> m_held;
  std::vector<TagChange> Release(const Key &key, proto::PlayerId player);
};

// A partner's quickhacks, shown on what they hack (docs/architecture/comms.md,
// "A partner's quickhacks"): the upload, then the effect it left, for the
// players linked with us only. Fed by what already crosses games (the
// host's NpcHackState and NpcStatus; on the host, its guests' NpcHack and
// the effects landing on its NPCs; for devices, DeviceUse and DeviceState's
// bits: Device below); our own are vanilla's and never here.
struct HackChange {
  enum class Kind { ShowUpload, HideUpload, ShowEffect, HideEffect };
  Kind kind{};
  proto::TargetRef target; // a shared NPC, or a device (its entity)
  proto::PlayerId player{};
  std::uint64_t action{}; // the program (ObjectAction record): its icon
  std::uint64_t effect{}; // effects: the status effect record (devices: kDevice*Effect)
  float seconds{};        // Show*: how long from now (0: unknown)
};

// What a partner's device quickhack left, for HackBoard::Device: the
// programs whose icons show it (0: the indicator's own).
struct DevicePrograms {
  std::uint64_t hacked{};   // any quickhack (kDeviceHacked came on)
  std::uint64_t glitch{};   // a distraction (kDeviceGlitching)
  std::uint64_t friendly{}; // a camera or turret turned (kDeviceFriendly)
};

class HackBoard {
public:
  static constexpr std::uint64_t kUnknownEffectUs = 120'000'000; // a backstop
  static constexpr std::size_t kMaxShown = 64;
  // A device quickhack with nothing lasting to show (it turned the device
  // off, opened it…): its indicator stays this long.
  static constexpr float kDeviceHackSeconds = 5.f;
  // The `effect` of a device's indicators: what came on (no status effect
  // names it).
  static constexpr std::uint64_t kDeviceHackedEffect = 1, kDeviceGlitchEffect = 2,
                                 kDeviceFriendlyEffect = 3;
  // An upload started (seconds: its length), or ended (done or failed).
  std::vector<HackChange> Upload(const proto::TargetRef &target, proto::PlayerId player,
                                 std::uint64_t action, float seconds, std::uint64_t nowUs);
  std::vector<HackChange> UploadEnded(const proto::TargetRef &target, proto::PlayerId player,
                                      std::uint64_t action);
  // An effect came onto the target from `player` (seconds: what is left of
  // it, 0 unknown) or left it (player kNoPlayer: whoever's it was).
  std::vector<HackChange> Effect(const proto::TargetRef &target, proto::PlayerId player,
                                 std::uint64_t effect, bool applied, float seconds,
                                 std::uint64_t nowUs);
  // The same on a shared NPC.
  std::vector<HackChange> Upload(proto::NpcId npc, proto::PlayerId player, std::uint64_t action,
                                 float seconds, std::uint64_t nowUs) {
    return Upload(NpcTarget(npc), player, action, seconds, nowUs);
  }
  std::vector<HackChange> UploadEnded(proto::NpcId npc, proto::PlayerId player,
                                      std::uint64_t action) {
    return UploadEnded(NpcTarget(npc), player, action);
  }
  std::vector<HackChange> Effect(proto::NpcId npc, proto::PlayerId player, std::uint64_t effect,
                                 bool applied, float seconds, std::uint64_t nowUs) {
    return Effect(NpcTarget(npc), player, effect, applied, seconds, nowUs);
  }
  // A device (its entity's static id) went from `before` to `after`
  // (kDevice* state bits) by `player`'s doing: the host's game hears it as
  // that guest's DeviceUse, a guest's as the host's live DeviceState (`by`).
  // No program crosses games for a device, so the bits that came on say
  // what shows: a distraction (kDeviceGlitching) or a turned camera or
  // turret (kDeviceFriendly) while it lasts, any other quickhack
  // (kDeviceHacked) for kDeviceHackSeconds. A bit that goes off hides its
  // indicator, whoever's it was (player kNoPlayer: the host's world's own
  // change, a glitch running out).
  std::vector<HackChange> Device(std::uint64_t entity, proto::PlayerId player, std::uint16_t before,
                                 std::uint16_t after, const DevicePrograms &programs,
                                 std::uint64_t nowUs);
  // The target is gone (dead, no longer shared, out of our world).
  std::vector<HackChange> ForgetTarget(const proto::TargetRef &target);
  std::vector<HackChange> ForgetNpc(proto::NpcId npc) { return ForgetTarget(NpcTarget(npc)); }
  // Shown only for linked players: a link made shows what is running, a
  // link broken hides it at once (kept, in case it comes back).
  std::vector<HackChange> SetLinked(proto::PlayerId player, bool linked, std::uint64_t nowUs);
  // The hacker vanished: nothing of theirs stays.
  std::vector<HackChange> Forget(proto::PlayerId player);
  std::vector<HackChange> Expire(std::uint64_t nowUs);
  std::vector<HackChange> Clear();
  bool Linked(proto::PlayerId player) const { return m_linked.contains(player); }
  std::size_t Shown() const;

  static proto::TargetRef NpcTarget(proto::NpcId npc) { return {proto::TargetKind::Npc, npc}; }
  static proto::TargetRef DeviceTarget(std::uint64_t entity) {
    return {proto::TargetKind::Entity, entity};
  }

private:
  struct Running {
    proto::TargetRef target;
    proto::PlayerId player{};
    bool upload{}; // else an effect
    std::uint64_t action{}, effect{};
    std::uint64_t untilUs{};
  };
  using Key = std::pair<std::pair<proto::TargetKind, std::uint64_t>, proto::PlayerId>;
  static Key KeyOf(const proto::TargetRef &target, proto::PlayerId player) {
    return {{target.kind, target.id}, player};
  }
  HackChange ChangeOf(const Running &running, bool show, std::uint64_t nowUs) const;
  // An effect on (or off) the target, its icon `action`.
  std::vector<HackChange> Show(const proto::TargetRef &target, proto::PlayerId player,
                               std::uint64_t action, std::uint64_t effect, float seconds,
                               std::uint64_t nowUs);
  std::vector<HackChange> Hide(const proto::TargetRef &target, proto::PlayerId player,
                               std::uint64_t effect, std::uint64_t nowUs);
  std::vector<Running> m_running;
  std::set<proto::PlayerId> m_linked;
  // The program each player last uploaded on each target: the effect's icon.
  std::map<Key, std::uint64_t> m_lastAction;
};

// ---- The ping key's hint, once (Tips.reds) ----

// Nobody finds the key alone. Shown the first quiet moment beside a partner
// (kTipReach, kTipCalm s of calm), for kTipFor s; pressed or shown to its
// end, it is seen for good. Something louder (a fight, a scene) takes it off
// and it comes back at the next quiet moment.
inline constexpr float kTipReach = 30.f, kTipCalm = 3.f, kTipFor = 12.f;
enum class Tip : std::uint8_t { Keep = 0, Show = 1, Hide = 2, Seen = 3 };
// `owed`: not seen yet, pings on; `calm`: no fight, scene, menu or offer, a
// partner up within kTipReach; `pressed`: the key, since the last ask;
// `since`: when it showed, or when the calm began.
Tip TipStep(bool owed, bool shown, bool calm, bool pressed, float now, float since);

// ---- A passenger's waypoint offered to the driver (Follow.reds) ----

// "Follow NAME's waypoint", on the phone's key for kFollowFor s. `taken`: the
// key, pressed; `stands`: the waypoint is there and its player aboard; `busy`:
// a call or another offer has the key; `since`: when it was offered. A press
// on one that no longer stands is no answer to anything.
inline constexpr float kFollowFor = 15.f;
enum class Follow : std::uint8_t { Keep = 0, Over = 1, Track = 2 };
Follow FollowStep(bool taken, bool stands, bool busy, float now, float since);

// A waypoint worth sending again: another kind, or moved more than 1 m.
bool Moved(const proto::Waypoint &a, const proto::Waypoint &b);
// ---- The phone's call to a partner, a link's change (Comms.reds acts on
// them through TandemCommsRules; core/src/comms_rules.cpp) ----

// tandem.ini `link`: auto (everyone consents), ask (a request each way),
// off (no links).
enum class LinkSetting : std::uint8_t { Auto = 0, Ask = 1, Off = 2 };
// The phone's call (PhoneContacts.reds): with links off, refused; their
// request offered on screen, accepted; ours standing with no call ringing
// (one they did not take, or from before they joined again) withdrawn
// first, then called again; else the call by the link as it stands:
// nothing between us, call; ours, cancel; theirs, answer; linked, hang up.
inline constexpr std::int32_t kCallLinksOff = -1, kCallAccept = -2;
inline constexpr std::int32_t kCallWithdrawn = 4; // + the link as it stands (0..3) after it
std::int32_t PhoneCall(LinkSetting setting, LinkState state, bool offeredThem, bool ringing);
// The call wants the link on: nothing between us, or their request.
bool CallsOn(LinkState state);
// What the log says the call does: "calling", "cancelling our call to",
// "answering", "hanging up on".
const char *CallWhat(LinkState state);
// What the player is told once the link was set: 1 our call cancelled
// (Phone-Cancelled), 2 our request sent with link = auto (Comms-LinkSent;
// LinkChanged says it for the others), 0 nothing.
std::int32_t CallNotice(bool done, LinkState state, LinkSetting setting);

// The ping key pressed on a partner's V or car (Comms.reds PressOnPartner).
// It never ends a link (the user, 2026-12-23): a partner crosses the
// crosshair of whoever pings an enemy in a fight, and the shared scans and
// party bars went with that press. Hanging up is the phone's.
enum class PartnerPress : std::uint8_t {
  Ping = 0,     // linked: the press pings, there, as anywhere else
  Call = 1,     // the phone's call: ask, ask again, or accept theirs
  LinksOff = 2, // told that links are off
  Asked = 3,    // our call still rings there: told so, not taken back
};
PartnerPress PressOnPartner(LinkSetting setting, LinkState state, bool ringing);

// A link with a player changed (Comms.reds LinkChanged): gone from the
// session; linked; the link broken; a new request of theirs (not the
// standing consent of a link we broke); our request out (said unless
// link = auto, where the call said it); nothing to say.
enum class LinkNews : std::uint8_t {
  None = 0,
  Gone = 1,
  Linked = 2,
  Broken = 3,
  Offer = 4,
  Sent = 5
};
LinkNews NewsOf(bool inSession, LinkState now, LinkState before, LinkSetting setting);
// The call ends with nothing between us: our call taken back or their
// request; not the old request a new call withdrew just before it
// (`justCalled`).
bool CallEnds(LinkState now, LinkState before, bool justCalled);

// The call view's time is up (Holocall.reds Tick; modes: 2 our call
// ringing, unanswered after 20 s; 3 on the call, its first 8 s, 30 with
// its choices up, then the party HUD shows the link; 4 not taken, its
// status shown 2 s). A clock gone back (a load) ends it too.
inline constexpr float kCallUnanswered = 20.f, kCallShown = 8.f, kCallShownChoices = 30.f,
                       kCallRefusedShown = 2.f;
bool CallLapsed(std::int32_t mode, float now, float since, bool choices);
} // namespace tandem::comms
