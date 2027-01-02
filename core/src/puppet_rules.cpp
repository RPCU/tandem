#include "tandem/puppet_rules.hpp"

#include "tandem/company.hpp"

#include <algorithm>
#include <cmath>
#include <format>
#include <iterator>
#include <map>
#include <string>

namespace tandem::puppets {
namespace {
// The game's hash of a name, and of a resource path in its lower case.
constexpr std::uint64_t Fnv(std::string_view text, std::uint64_t hash = 0xCBF29CE484222325) {
  for (const unsigned char c : text)
    hash = (hash ^ c) * 0x100000001B3;
  return hash;
}
} // namespace

Look LookStep(bool dressed, bool lookChanged, bool bodyOn, float lookRetryAt, float now) {
  if (!dressed)
    return Look::Dress;
  if (lookChanged)
    return Look::Redress;
  return !bodyOn && now >= lookRetryAt ? Look::Retry : Look::Keep;
}

Piece PieceStep(bool loaded, bool failed, bool isAppearance, float waited) {
  if (loaded)
    return isAppearance ? Piece::Wear : Piece::LeaveOff;
  if (failed)
    return Piece::Wear;
  return waited >= kPieceLoads ? Piece::LeaveOff : Piece::Wait;
}

std::vector<proto::ShapePart> ShapeSteps(const std::vector<proto::ShapePart> &worn,
                                         const std::vector<proto::ShapePart> &wanted) {
  std::vector<proto::ShapePart> steps;
  for (const auto &part : wanted)
    if (part.region && part.target && !std::ranges::contains(worn, part) &&
        !std::ranges::contains(steps, part.region, &proto::ShapePart::region))
      steps.push_back(part);
  for (const auto &part : worn)
    if (!std::ranges::contains(wanted, part.region, &proto::ShapePart::region))
      steps.push_back({part.region, 0});
  return steps;
}

Dressed DressStep(bool clothesOn, float waited, bool again, bool needed) {
  if (clothesOn || needed)
    return Dressed::Show;
  return waited >= (again ? kRedressMost : kDressMost) ? Dressed::Late : Dressed::Wait;
}

std::vector<proto::ShapePart> ShownShape(std::vector<proto::ShapePart> shape, bool chestCovered) {
  if (chestCovered)
    std::erase_if(shape, [](const auto &part) { return part.region == Fnv("breast"); });
  return shape;
}

Relook RelookStep(bool wears, std::uint64_t worn, std::uint64_t wanted) {
  if (!wears)
    return Relook::Schedule;
  return worn == wanted ? Relook::Keep : Relook::Rebuild;
}

bool StandsIn(std::string_view record) {
  return record.starts_with("Character.TandemPuppet") && record != "Character.TandemPuppetTest";
}

Arm ArmStep(bool dressed, bool heldChanged, float armCheckAt, float now, bool handBusy) {
  if (!dressed || handBusy)
    return Arm::Keep;
  if (heldChanged)
    return Arm::Rearm;
  return armCheckAt > 0.0f && now >= armCheckAt ? Arm::Check : Arm::Keep;
}

std::string_view ArmsGroup(std::string_view holstered) {
  for (std::string_view group :
       {"holstered_mantis", "holstered_strong", "holstered_nanowire", "holstered_launcher"})
    if (holstered == group)
      return group;
  return "holstered_default";
}

bool ArmsPart(std::string_view component) {
  return component.starts_with("a0_") || component.find("nail") != std::string_view::npos ||
         component == "right_arm" || component == "left_arm";
}

Arms ArmsStep(bool hide, bool hidden, float armsCheckAt, float now) {
  if (!hide)
    return hidden ? Arms::Show : Arms::Keep;
  return !hidden || now >= armsCheckAt ? Arms::Hide : Arms::Keep;
}

Plates PlatesStep(bool settled, bool seen, float since) {
  if (since >= kPlatesHeldS)
    return Plates::Done;
  if (!settled)
    return Plates::Hold;
  return seen ? Plates::Done : Plates::Go;
}

namespace {
constexpr std::string_view kBodies = "base\\characters\\common\\player_base_bodies\\appearances\\";
constexpr std::uint64_t Body(std::string_view app) { return Fnv(app, Fnv(kBodies)); }
// The skins of the creator; an app names an appearance for each, by body.
constexpr std::string_view kSkins[] = {
    "01_ca_pale",   "01_ca_pale_00_warm_ivory", "02_ca_limestone",      "02_ca_limestone_00_beige",
    "03_ca_senna",  "03_ca_senna_00_amber",     "03_ca_senna_01_honey", "03_ca_senna_02_band",
    "04_ca_almond", "04_ca_almond_00_umber",    "05_bl_espresso",       "06_bl_dark",
};
// The skin of a look: its torso's appearance (always there), else its arms'.
std::string_view SkinOf(const std::vector<proto::AppearanceKey> &look, bool male) {
  struct Part {
    std::string_view app, woman, man;
  };
  for (const Part &part : {Part{"t0_000_base__full.app", "t0_000_pwa_base__", "t0_000_pma_base__"},
                           Part{"a0_000_base__full.app", "a0_000_pwa_base__", "a0_000_pma_base__"}})
    for (const auto &key : look)
      if (key.resource == Body(part.app))
        for (const auto skin : kSkins)
          if (key.definition == Fnv(skin, Fnv(male ? part.man : part.woman)))
            return skin;
  return {};
}

// The game's name of an eye, lash or brow app that ArchiveXL renames
// (its PlayerCustomization{Eyes,Lashes,Brows}Fix.xl; research appearance.md
// §13.500), any other as it is.
std::uint64_t GamesApp(std::uint64_t resource) {
  static const auto kRenamed = [] {
    std::map<std::uint64_t, std::uint64_t> renamed;
    const std::string heads = "characters\\head\\player_base_heads\\appearances\\head\\";
    const auto add = [&](const std::string &part, const std::string &rest) {
      for (const char *body : {"_pwa", "_pma"})
        renamed[Fnv("archive_xl\\" + heads + part + body + rest)] =
            Fnv("base\\" + heads + part + rest);
    };
    add("he_000", "__basehead.app");
    add("hel_000", "__basehead.app");
    for (int brow = 1; brow <= 13; ++brow)
      add("eyebrows\\heb_000", std::format("__basehead_{:02}.app", brow));
    return renamed;
  }();
  const auto found = kRenamed.find(resource);
  return found == kRenamed.end() ? resource : found->second;
}

bool Has(const std::vector<proto::AppearanceKey> &look, const proto::AppearanceKey &key) {
  return std::ranges::any_of(look, [&](const proto::AppearanceKey &other) {
    return other.definition == key.definition && GamesApp(other.resource) == GamesApp(key.resource);
  });
}
} // namespace

bool SameLook(const std::vector<proto::AppearanceKey> &worn,
              const std::vector<proto::AppearanceKey> &wanted) {
  const auto within = [](const auto &look, const auto &other) {
    return std::ranges::all_of(look, [&](const auto &key) { return Has(other, key); });
  };
  return !worn.empty() && worn.size() == wanted.size() && within(worn, wanted) &&
         within(wanted, worn);
}

std::optional<ArmsSwap> ArmsAlone(const std::vector<proto::AppearanceKey> &worn,
                                  const std::vector<proto::AppearanceKey> &wanted) {
  // What one has and the other lacks, wherever each stands in it: a look read
  // again may name the same head in another order. All of it after the torso.
  const auto lacks = [](const std::vector<proto::AppearanceKey> &look,
                        const std::vector<proto::AppearanceKey> &other)
      -> std::optional<std::vector<proto::AppearanceKey>> {
    const auto torso =
        std::ranges::find(look, Body("t0_000_base__full.app"), &proto::AppearanceKey::resource);
    std::vector<proto::AppearanceKey> out;
    for (auto key = look.begin(); key != look.end(); ++key) {
      if (Has(other, *key) || Has(out, *key))
        continue;
      if (torso == look.end() || key <= torso)
        return std::nullopt;
      out.push_back(*key);
    }
    return out;
  };
  auto off = lacks(worn, wanted), on = lacks(wanted, worn);
  if (!off || !on)
    return std::nullopt;
  ArmsSwap swap{std::move(*off), std::move(*on)};
  if (swap.off.empty() || swap.on.empty())
    return std::nullopt;
  return swap;
}

std::vector<proto::AppearanceKey> DrawnArmsKeys(const std::vector<proto::AppearanceKey> &look,
                                                bool male, DrawnArms arms) {
  // The creator's groups unholstered_mantis, _strong, _nanowire, _launcher:
  // their options with no brand. `nails`: an app with the plain nails' own
  // appearance names.
  struct Drawn {
    std::string_view base, cyberware, nails;
    std::string_view strikes; // its blades, cable, knuckles or round
  };
  static constexpr Drawn kDrawn[] = {
      {},
      {"arms\\mantisblade\\a0_000_unholstered_mantisblade__base.app",
       "arms\\mantisblade\\a0_000_unholstered_mantisblade__cyberware_01.app",
       "arms\\mantisblade\\a0_000_unholstered_mantisblade__nails.app",
       "a0_003__mantisblade\\appearances\\a0_003_wa__mantisblades_edge.app"},
      {"arms\\strong_arms\\a0_000_unholstered_strong_arms__base.app",
       "arms\\strong_arms\\a0_000_unholstered_strong_arms__cyberware_01.app", "",
       "a0_005__strongarms\\appearances\\a0_005_wa_strongarms_knuckles.app"},
      {"arms\\monowire_whip\\a0_000_unholstered_monowire_whip.app", "", "",
       "a0_002__monowire_whip\\appearances\\a0_002_wa__monowire_whip_cable.app"},
      {"arms\\launcher\\a0_000_unholstered_launcher__base.app",
       "arms\\launcher\\a0_000_unholstered_launcher__cyberware_01.app",
       "arms\\launcher\\a0_000_unholstered_launcher__nails.app",
       "a0_006__launcher\\entities\\appearances\\a0_006_ma__launcher_fragment.app"},
  };
  const auto index = static_cast<std::size_t>(arms);
  const auto skin = SkinOf(look, male);
  std::vector<proto::AppearanceKey> keys;
  if (arms == DrawnArms::None || index >= std::size(kDrawn) || skin.empty())
    return keys;
  const auto &drawn = kDrawn[index];
  const auto toned = Fnv(skin, Fnv(male ? "male__" : "female__"));
  for (const auto app : {drawn.base, drawn.cyberware})
    if (!app.empty())
      keys.push_back({Body(app), toned});
  for (const auto &key : look)
    if (!drawn.nails.empty() && key.resource == Body("a0_000_base__nails.app"))
      keys.push_back({Body(drawn.nails), key.definition});
  keys.push_back({Fnv(drawn.strikes, Fnv("base\\characters\\cyberware\\player\\")),
                  Fnv(male ? "male_base" : "female_base")});
  return keys;
}

DrawnArms DrawnArmsOf(std::string_view armsGroup) {
  return armsGroup == "holstered_mantis"     ? DrawnArms::Mantis
         : armsGroup == "holstered_strong"   ? DrawnArms::Strong
         : armsGroup == "holstered_nanowire" ? DrawnArms::Nanowire
         : armsGroup == "holstered_launcher" ? DrawnArms::Launcher
                                             : DrawnArms::None;
}

std::string_view DrawnGroup(DrawnArms arms) {
  switch (arms) {
  case DrawnArms::Mantis:
    return "unholstered_mantis";
  case DrawnArms::Strong:
    return "unholstered_strong";
  case DrawnArms::Nanowire:
    return "unholstered_nanowire";
  case DrawnArms::Launcher:
    return "unholstered_launcher";
  case DrawnArms::None:
    break;
  }
  return {};
}

std::string ElementGroup(DrawnArms arms, std::string_view element) {
  const auto drawn = DrawnGroup(arms);
  if (drawn.empty())
    return {};
  const bool known = element == "chemical" || element == "electric" || element == "thermal";
  return "elemental_" + std::string(drawn.substr(drawn.find('_') + 1)) + "_" +
         std::string(known ? element : "base");
}

std::vector<proto::AppearanceKey>
DrawnArmsToWear(const proto::Appearance &appearance, bool male, DrawnArms arms,
                const std::function<bool(std::uint64_t resource)> &has) {
  std::vector<proto::AppearanceKey> keys;
  if (arms == DrawnArms::None)
    return keys;
  const bool said =
      appearance.drawnArms == static_cast<std::uint8_t>(arms) && !appearance.drawn.empty();
  bool lacks = !said;
  if (said)
    for (const auto &key : appearance.drawn) {
      // (The nails of a hand: the monowire's group names the plain ones, or
      // the first-person ones, which a look in third person has already.)
      if (key.resource == Body("a0_000_fpp__nails.app") ||
          std::ranges::contains(appearance.look, key) || std::ranges::contains(keys, key))
        continue;
      if (has(key.resource))
        keys.push_back(key);
      else
        lacks = true;
    }
  if (!lacks)
    return keys;
  auto plain = DrawnArmsKeys(appearance.look, male, arms);
  return plain.empty() ? keys : plain;
}

FeetSplit SplitFeet(const std::vector<proto::AppearanceKey> &look, bool shod) {
  constexpr auto kRaised = Body("l0_000_base__full.app"), kFlat = Body("l0_000_base__cs_flat.app");
  if (!std::ranges::contains(look, kRaised, &proto::AppearanceKey::resource) ||
      !std::ranges::contains(look, kFlat, &proto::AppearanceKey::resource))
    return {look, {}};
  FeetSplit split;
  for (const auto &key : look)
    if (key.resource != kRaised && key.resource != kFlat)
      split.look.push_back(key);
    else if (key.resource == (shod ? kRaised : kFlat))
      split.feet.push_back(key);
  return split;
}

bool Reseats(bool dressed, bool seatChanged) { return dressed && seatChanged; }

bool YieldsSeat(bool yielded, bool driverSeat, bool claimed) {
  return claimed && !yielded && !driverSeat;
}

Seat SeatStep(bool wantsSeat, float seatRetryAt, bool seated, float seatCheckAt, float now) {
  if (wantsSeat && now >= seatRetryAt)
    return Seat::Try;
  return seated && seatCheckAt > 0.0f && now >= seatCheckAt ? Seat::Check : Seat::Keep;
}

bool FollowsCar(bool car, bool ourWheel) { return car && !ourWheel; }

bool Posed(bool dressed, bool mirror) { return dressed && !mirror; }

bool ReattachDue(bool controlled, float reattachAt, float now) {
  return !controlled && reattachAt > 0.0f && now > reattachAt;
}

bool ControllerDue(bool mirror, bool controlled, bool wants, bool seatMoving) {
  return !mirror && !controlled && wants && !seatMoving;
}

bool KeepsBody(bool mirror, bool controlled, bool mounted, bool inWorkspot, bool busy) {
  return !mirror && controlled && !mounted && !inWorkspot && !busy;
}

bool ArrivalDue(float arrivalAt, float now) { return arrivalAt > 0.0f && now >= arrivalAt; }

bool PutThere(float metres, float seconds) {
  return metres >= kPutMetres && metres > kPutSpeed * std::max(seconds, 0.f);
}

Jump JumpOf(const JumpAsk &ask) {
  if (ask.watches)
    return Jump::Plain;
  if (ask.put && ask.metres >= kPutMetres && ask.tier < 3 && !ask.hidden && !ask.unseen)
    return Jump::Glitch;
  return ask.metres > kArrivalMetres ? Jump::Hidden : Jump::Plain;
}

bool GuestUnseen(bool quest, bool fights, int tier, float metres) {
  return metres <= story::kCompanyNear && story::PeaceRefuses(quest, fights, tier, false);
}

bool GlitchOnScreen(bool watches, int tier, bool moment) { return !watches && !moment && tier < 3; }

SeatSettle SettleSeat(SeatWant want, SeatSeen seen, SeatFlight flight, float since,
                      std::int32_t tries, bool rebuilt) {
  const bool stuck = rebuilt && tries > kSeatTries;
  const bool landed = flight == SeatFlight::None ||
                      seen == (flight == SeatFlight::In ? SeatSeen::In : SeatSeen::Out);
  if (!landed && since < (stuck ? kSeatStuck : kSeatRequest))
    return {flight, SeatAct::None, tries, false};
  if (want == SeatWant::Moving)
    return {SeatFlight::None, SeatAct::None, tries, false};
  if (seen == (want == SeatWant::Seat ? SeatSeen::In : SeatSeen::Out)) {
    // Right: the tries are forgotten once it stays so (a mount may let go
    // again the next tick), and never between two seats.
    const bool steady =
        want != SeatWant::Again && flight == SeatFlight::None && since >= kSeatRequest;
    return {SeatFlight::None, SeatAct::None, steady ? 0 : tries, steady};
  }
  // In its seat by our word, not by the engine's: as a mount just asked for.
  if (seen == SeatSeen::Out && flight == SeatFlight::None)
    return {SeatFlight::In, SeatAct::None, tries, false};
  // A request lost is a try, and so is a mount nobody asked for (the body's
  // own mind puts it back); a mount of ours that lands after its word went,
  // or while it is seated again and again, is not.
  // On foot such a mount comes again and again: the second ends it, with a new
  // body whatever it was given before (that one was never in the car).
  const bool back = landed && flight == SeatFlight::None && want == SeatWant::Foot;
  if (back)
    tries += kSeatBack;
  else if (!landed || (flight == SeatFlight::None && want != SeatWant::Again))
    ++tries;
  if (tries > kSeatTries && (back || !rebuilt))
    return {SeatFlight::None, SeatAct::Rebuild, 0, false};
  tries = std::min(tries, kSeatTries + 1);
  if (seen != SeatSeen::Out)
    return {SeatFlight::Out, SeatAct::Dismount, tries, false};
  return {SeatFlight::None, SeatAct::Reseat, tries, false};
}

FootAct FootStep(bool ours, float since, float again, bool inView) {
  const bool handed = again >= 0.f, waits = handed && again < kFootAgain;
  if (ours)
    return since >= kFootMost && !waits ? FootAct::Done : FootAct::None;
  if (since < kFootSeen)
    return FootAct::None;
  if (!handed)
    return FootAct::HandOver;
  if (waits || since < kFootSoon || (inView && since < kFootMost))
    return FootAct::None;
  return FootAct::Rebuild;
}

bool LostController(bool controlled, bool ours, bool held) { return controlled && !ours && !held; }

bool LostForGood(float lostFor) { return lostFor >= kLostFor; }

bool SeatPoseLate(std::uint64_t posed, std::uint64_t seatPosed, float since) {
  return seatPosed != 0 && posed <= seatPosed + kSeatPoseUs && since < kSeatPoseWait;
}

bool ColliderOff(bool off, float flat, float rise) {
  if (flat < 0.0f || std::fabs(rise) > (off ? kContactRiseOn : kContactRise))
    return false;
  return flat <= (off ? kContactOn : kContactOff);
}

SeatMove EnterMove(bool fromFoot, float distance, float vehicleSpeed, bool guarded) {
  if (!guarded || !fromFoot || distance < 0.f || distance > kSeatMoveReach ||
      vehicleSpeed > kSeatMoveStill)
    return SeatMove::Instant;
  return SeatMove::Animated;
}

SeatMove ExitMove(float sinceHardExit, float vehicleSpeed, bool guarded) {
  if (!guarded || (sinceHardExit >= 0.f && sinceHardExit < kHardExitSeconds) ||
      vehicleSpeed > kSeatMoveStill)
    return SeatMove::Instant;
  return SeatMove::Animated;
}

float SeatMoveSeconds(float authored) {
  if (!(authored > 0.f))
    return 1.5f;
  return std::clamp(authored, 1.f, 3.f);
}

VehicleGo VehicleGoStep(bool holds, bool mounted, float waited, float sinceOut) {
  if (!holds)
    return VehicleGo::Goes;
  if (sinceOut < 0.f)
    return VehicleGo::LetOut;
  // Out of the seat, its state machine a frame or two behind: left to it
  // (LostSeatStep takes over when it stays).
  if (!mounted && waited < kGoMost)
    return VehicleGo::Waits;
  if (sinceOut < kGoOutAgain)
    return VehicleGo::Waits;
  return waited < kGoMost ? VehicleGo::LetOut : VehicleGo::LetAgain;
}

int LostSeatStep(int state, bool gone, float seconds, int done) {
  constexpr int kNone = 0, kTransition = 4, kScene = 7;
  constexpr float kFirst = 2.f, kNext = 3.f, kLonger = 10.f;
  if (state == kNone || done >= 3)
    return 0;
  if (state == kScene)
    return gone && seconds >= kLonger ? 4 : 0;
  const float first = gone && state != kTransition ? kFirst : kLonger;
  const float due = first + kNext * static_cast<float>(done);
  return seconds >= due ? done + 1 : 0;
}

SeatEnd SeatMoveEnd(bool mounted, bool inSeatSlot, bool inSeatWorkspot, float late) {
  if (mounted && inSeatWorkspot)
    return SeatEnd::Took;
  if (mounted && late < kSeatSettle)
    return SeatEnd::Wait;
  if (mounted && inSeatSlot)
    return SeatEnd::InSlot;
  return SeatEnd::Again;
}

float ReattachDelay(float sinceHardExit) {
  return sinceHardExit >= 0.f && sinceHardExit < kHardExitSeconds ? 0.1f : 0.5f;
}

std::uint64_t ArmColoursOf(int first, int second) {
  if (first < 0 || second < 0)
    return 0;
  return proto::kArmColoursOn | (static_cast<std::uint64_t>(first) & 0xFFFFFF) << 24 |
         (static_cast<std::uint64_t>(second) & 0xFFFFFF);
}

SceneArmColours::Step SceneArmColours::Next(bool ours, bool gameSet,
                                            std::span<const Partner> there) {
  if (gameSet)
    m_on = 0;
  const auto styled = [](const Partner &partner) { return partner.colours != 0; };
  auto worn = std::ranges::find_if(
      there, [&](const Partner &partner) { return styled(partner) && partner.player == m_whose; });
  if (worn == there.end())
    worn = std::ranges::find_if(there, styled);
  const auto wanted = ours || worn == there.end() ? 0 : worn->colours;
  m_whose = wanted ? worn->player : proto::kNoPlayer;
  if (wanted == m_on)
    return Step::Keep;
  m_on = wanted;
  return wanted ? Step::Theirs : Step::Ours;
}

bool ObstacleOn(bool mounted, bool away) { return !mounted && !away; }
} // namespace tandem::puppets
