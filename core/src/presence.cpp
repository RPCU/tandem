#include "tandem/presence.hpp"

#include <algorithm>
#include <cmath>
#include <iterator>
#include <numbers>
#include <utility>

namespace tandem::presence {
namespace {
using movement::Detailed;
using movement::Placement;

using movement::Swim;

bool InWater(Swim swim) { return swim == Swim::Surface || swim == Swim::Diving; }

bool IsJump(Detailed detailed) {
  return detailed == Detailed::Jump || detailed == Detailed::DoubleJump ||
         detailed == Detailed::ChargeJump || detailed == Detailed::HoverJump ||
         detailed == Detailed::LadderJump;
}

// A landing by the state machine's own word, else by how fast it fell.
std::uint8_t LandStrength(Detailed detailed, float fall) {
  switch (detailed) {
  case Detailed::RegularLand:
    return 0;
  case Detailed::HardLand:
    return 1;
  case Detailed::VeryHardLand:
  case Detailed::DeathLand:
  case Detailed::SuperheroLand:
  case Detailed::SuperheroLandRecovery:
    return 2;
  default:
    return fall >= Observer::kVeryHardFall ? 2 : fall >= Observer::kHardFall ? 1 : 0;
  }
}
} // namespace

void Observer::Move(const proto::Vec3 &position, std::uint16_t flags, bool crouched, float dt) {
  // The same instant again (a second tick in one frame): nothing elapsed,
  // nothing to read. Taken as a jump it reset the stride every other call:
  // no footstep and no stroke was ever heard (presence-audio, presence-swim
  // 2026-12-21).
  if (dt == 0.f)
    return;
  m_sinceHurt += std::max(dt, 0.f);
  const auto move = movement::Unpack(flags);
  const auto placement = movement::PlacementOf(move);
  if (!m_moved) {
    m_moved = true;
    m_position = position;
    m_placement = placement;
    m_detailed = move.detailed;
    // Already swimming when first seen: its water is there, with no splash.
    m_swim = move.swim;
    if (InWater(m_swim))
      Emit(Kind::WaterEnter,
           static_cast<std::uint8_t>(kWaterQuiet | (m_swim == Swim::Diving ? kWaterUnder : 0)));
    return;
  }
  const float dx = position.x - m_position.x, dy = position.y - m_position.y,
              dz = position.z - m_position.z;
  const float flat = std::sqrt(dx * dx + dy * dy);
  m_position = position;
  const auto before = m_placement;
  const auto was = m_detailed;
  m_placement = placement;
  m_detailed = move.detailed;

  // What the state machine entered: the game's scripts post a sound or an
  // effort for each of these (engine/presence.md).
  if (move.known && move.detailed != was) {
    if (move.detailed == Detailed::Climb)
      Emit(Kind::Climb);
    else if (move.detailed == Detailed::Vault)
      Emit(Kind::Vault);
    else if (move.detailed == Detailed::Dodge || move.detailed == Detailed::DodgeAir)
      Emit(Kind::Dash, move.detailed == Detailed::DodgeAir ? 1 : 0);
    else if (was == Detailed::Slide && placement == Placement::Ground)
      Emit(Kind::SlideEnd);
  }

  // In and out of the water, under and back up: the swimming states' own
  // effects and sounds (engine/presence.md). Climbing out is out.
  if (move.swim != m_swim) {
    const bool was = InWater(m_swim), now = InWater(move.swim);
    if (!was && now)
      Emit(Kind::WaterEnter, move.swim == Swim::Diving ? kWaterUnder : 0);
    else if (was && !now)
      Emit(Kind::WaterExit);
    else if (was && now)
      Emit(move.swim == Swim::Diving ? Kind::Dive : Kind::Surface);
    m_swim = move.swim;
    m_sinceStroke = 0.f;
  }

  // Put somewhere else (a teleport, a fast travel): nothing was walked.
  if (flat > kTeleport || std::abs(dz) > kTeleport || dt <= 0.f) {
    m_walked = 0.f;
    m_fall = 0.f;
    m_speed = 0.f;
    m_swimSpeed = 0.f;
    return;
  }

  // Swimming: a stroke every so often while it moves, faster when it
  // swims fast; treading water makes none.
  if (InWater(m_swim)) {
    const float speed = std::sqrt(flat * flat + dz * dz) / dt;
    m_swimSpeed += (speed - m_swimSpeed) * std::min(1.f, dt / 0.15f);
    m_walked = 0.f;
    m_fall = 0.f;
    if (m_swimSpeed < kSwimIdleSpeed) {
      // The first stroke after a rest comes soon.
      m_sinceStroke = kStrokeSeconds * 0.5f;
      return;
    }
    const bool fast = m_swimSpeed >= kSwimFastSpeed;
    m_sinceStroke += dt;
    if (m_sinceStroke >= (fast ? kFastStrokeSeconds : kStrokeSeconds)) {
      m_sinceStroke = 0.f;
      Emit(Kind::Stroke, static_cast<std::uint8_t>((m_swim == Swim::Diving ? kStrokeDiving : 0) |
                                                   (fast ? kStrokeFast : 0)));
    }
    return;
  }

  // Off the ground and back.
  if (placement == Placement::Air) {
    m_fall = std::max(m_fall, -dz / dt);
    // A second jump in the air is a jump too.
    if (IsJump(move.detailed) && (before != Placement::Air || (was != move.detailed)))
      Emit(Kind::Jump, move.detailed == Detailed::Jump ? 0 : 1);
    m_walked = 0.f;
    return;
  }
  if (before == Placement::Air && placement == Placement::Ground) {
    Emit(Kind::Land, LandStrength(move.detailed, m_fall));
    m_fall = 0.f;
    // Both feet are down: the next plant is half a stride away.
    m_walked = 0.f;
    return;
  }
  m_fall = 0.f;

  if (placement == Placement::Ladder) {
    m_walked += std::abs(dz);
    if (m_walked >= kRung) {
      m_walked -= kRung;
      Emit(Kind::Step, static_cast<std::uint8_t>(static_cast<std::uint8_t>(Gait::Walk) |
                                                 kStepLadder | (m_left ? kStepLeft : 0)));
      m_left = !m_left;
    }
    return;
  }
  if (placement != Placement::Ground || move.detailed == Detailed::Slide ||
      move.detailed == Detailed::Dodge) {
    // Swimming, climbing, carried, sliding, dashing: no foot is planted.
    m_walked = 0.f;
    return;
  }

  // Faster than anyone runs: carried (seated in a car whose sender fills
  // no flags), not walking.
  if (flat / dt > kCarried) {
    m_walked = 0.f;
    m_speed = 0.f;
    return;
  }
  // On its feet. The speed is smoothed over ≈0.15 s: one late frame of
  // the interpolation must not turn a walk into a sprint.
  const float blend = std::min(1.f, dt / 0.15f);
  m_speed += (flat / dt - m_speed) * blend;
  if (m_speed < kIdleSpeed) {
    // Standing: the first step after it comes half a stride in.
    m_walked = kStride[static_cast<std::size_t>(m_gait)] * 0.5f;
    return;
  }
  m_gait = crouched                 ? Gait::Sneak
           : m_speed < kRunSpeed    ? Gait::Walk
           : m_speed < kSprintSpeed ? Gait::Run
                                    : Gait::Sprint;
  m_walked += flat;
  const float stride = kStride[static_cast<std::size_t>(m_gait)];
  if (m_walked >= stride) {
    // One plant per frame at most: a hitch does not rattle.
    m_walked = std::min(m_walked - stride, stride * 0.5f);
    Emit(Kind::Step,
         static_cast<std::uint8_t>(static_cast<std::uint8_t>(m_gait) | (m_left ? kStepLeft : 0)));
    m_left = !m_left;
  }
}

void Observer::Health(std::uint8_t code) {
  if (m_health && code < *m_health && m_sinceHurt >= kHurtGapSeconds) {
    const int lost = *m_health - code;
    // Lighter than 1 % is a tick of an effect, not a hit worth a grunt.
    if (lost >= 3) {
      Emit(Kind::Hurt, lost >= 77 ? 2 : lost >= 26 ? 1 : 0); // 30 %, 10 %
      m_sinceHurt = 0.f;
    }
  }
  m_health = code;
}

void Observer::Held(std::uint64_t right) {
  if (m_right && *m_right != right) {
    if (right != 0)
      Emit(Kind::Draw); // from nothing, or one weapon for another
    else
      Emit(Kind::Holster);
  }
  m_right = right;
}

void Observer::Life(proto::Life life) {
  if (m_life && *m_life != life) {
    if (*m_life == proto::Life::Up)
      Emit(Kind::Down);
    else if (life == proto::Life::Up)
      Emit(Kind::Up);
  }
  m_life = life;
}

void Observer::Abilities(std::uint8_t bits) {
  if (m_abilities && *m_abilities != bits) {
    if (const auto on = static_cast<std::uint8_t>(bits & ~*m_abilities))
      Emit(Kind::AbilityOn, on);
    if (const auto off = static_cast<std::uint8_t>(*m_abilities & ~bits))
      Emit(Kind::AbilityOff, off);
  }
  m_abilities = bits;
}

std::vector<Event> Observer::Take() { return std::exchange(m_events, {}); }

std::uint8_t HealthCode(float fraction) {
  if (!(fraction > 0.f))
    return 0;
  const auto code = static_cast<int>(std::lround(std::min(fraction, 1.f) * 255.f));
  return static_cast<std::uint8_t>(std::max(code, 1));
}

float HealthFraction(std::uint8_t code) { return static_cast<float>(code) / 255.f; }

bool Gate::ShouldSend(std::uint8_t health, std::uint8_t flags, std::uint64_t nowUs) {
  bool send = !m_sent || flags != m_flags;
  if (!send && health != m_health) {
    const bool lostNow = health + kLossNow <= m_health || health == 0;
    send = lostNow || nowUs - m_atUs >= kGapUs;
  }
  if (send) {
    m_sent = true;
    m_health = health;
    m_flags = flags;
    m_atUs = nowUs;
  }
  return send;
}

std::optional<proto::Presence> LoadingMark::Step(std::optional<proto::Presence> fromGame,
                                                 bool loading, std::uint64_t nowUs) {
  if (fromGame)
    m_last = fromGame;
  if (!loading)
    m_sinceUs = 0;
  else if (m_sinceUs == 0)
    m_sinceUs = nowUs;
  const bool say = m_last && loading && nowUs - m_sinceUs >= kLoadingFor;
  if (say == m_said && !fromGame)
    return std::nullopt;
  m_said = say;
  auto out = m_last;
  if (out && say)
    out->flags |= proto::kPresenceLoading;
  return out;
}

const char *NameOf(Status status) {
  constexpr const char *names[] = {"up",   "down",   "out",    "elsewhere", "scene",
                                   "menu", "remote", "silent", "loading"};
  return names[static_cast<std::size_t>(status)];
}

Status StatusOf(proto::Life life, proto::Place place, std::uint8_t tier, std::uint8_t storyFlags,
                bool paused, std::uint8_t presenceFlags, bool remote, bool silent) {
  if (life == proto::Life::Out)
    return Status::Out;
  if (life == proto::Life::Down)
    return Status::Down;
  if (silent)
    return Status::Silent;
  if (presenceFlags & proto::kPresenceLoading)
    return Status::Loading;
  if (place != proto::Place::City ||
      (storyFlags & (proto::kStoryBraindance | proto::kStoryReplacer)))
    return Status::Elsewhere;
  // Watching the host's moment through its camera (story.md, "Spectating").
  if (tier >= 3 || (storyFlags & proto::kStorySpectating))
    return Status::Scene;
  if (paused || (presenceFlags & proto::kPresenceMenu))
    return Status::Menu;
  // Its body stands where it is; its eyes are on what it controls.
  if (remote)
    return Status::Remote;
  return Status::Up;
}

bool Noticed(bool was, float meter) { return meter >= (was ? kNoticedUntil : kNoticedFrom); }

namespace {
// Corpo Plaza, the Glen, Japantown: 2.51's sectors (research §13.540).
constexpr proto::Vec3 kRecordPlayers[] = {
    {-1608.87f, 359.98f, 50.f}, {-1518.67f, -975.34f, 87.17f}, {-785.19f, 984.03f, 29.12f}};
} // namespace

bool PlaysRecord(std::int32_t fact, const proto::Vec3 &at) {
  return fact > 0 && std::ranges::any_of(kRecordPlayers, [&](const proto::Vec3 &player) {
           return std::hypot(player.x - at.x, player.y - at.y, player.z - at.z) <= kRecordHome;
         });
}

Eyes EyesOf(Status status, bool hidden, std::uint8_t presenceFlags, std::uint8_t timeAbilities,
            bool uploads) {
  if (hidden || (status != Status::Up && status != Status::Menu))
    return Eyes::Cut;
  if (uploads || (timeAbilities & proto::kTimeHacking))
    return Eyes::Hack;
  if (timeAbilities & proto::kTimeScanning)
    return Eyes::Scan;
  return presenceFlags & proto::kPresenceCall ? Eyes::Call : Eyes::None;
}

bool RecordNear(bool was, bool plays, float metres) {
  return plays && metres >= 0.f && metres <= (was ? kRecordGone : kRecordNear);
}

RecordMusic RecordStep(RecordMusic was, bool ours, bool beside) {
  const bool hushed = beside && (was.hushed || ours);
  return {.theirs = beside && !hushed, .hushed = hushed};
}

Bearing BearingOf(const proto::Vec3 &camera, const proto::Vec3 &forward, float halfFov,
                  const proto::Vec3 &target) {
  Bearing out;
  const float dx = target.x - camera.x, dy = target.y - camera.y, dz = target.z - camera.z;
  out.distance = std::sqrt(dx * dx + dy * dy + dz * dz);
  const float flat = std::sqrt(dx * dx + dy * dy);
  const float forwardFlat = std::sqrt(forward.x * forward.x + forward.y * forward.y);
  if (flat < 1e-4f || forwardFlat < 1e-4f) {
    // Right above or below us, or a camera looking straight up or down.
    out.inView = out.distance < 1e-3f;
    return out;
  }
  // Positive to the right: the world is right-handed, Z up, so a target to
  // the right of the view direction has a negative cross product.
  const float cross = forward.x * dy - forward.y * dx;
  const float dot = forward.x * dx + forward.y * dy;
  out.angle = std::atan2(-cross, dot);
  out.pitch = std::atan2(dz, flat) - std::atan2(forward.z, forwardFlat);
  // The vertical field of view of a 16:9 frame.
  const float halfVertical = std::atan(std::tan(halfFov) * 9.f / 16.f);
  out.inView = std::abs(out.angle) <= halfFov && std::abs(out.pitch) <= halfVertical;
  const float quarter = std::numbers::pi_v<float> / 4.f;
  out.side = std::abs(out.angle) <= quarter         ? 0
             : std::abs(out.angle) >= 3.f * quarter ? 2
             : out.angle > 0.f                      ? 1
                                                    : 3;
  return out;
}

ScreenPoint ProjectOf(const proto::Vec3 &camera, const proto::Vec3 &forward,
                      const proto::Vec3 &right, float halfFov, bool vertical, float aspect,
                      const proto::Vec3 &target) {
  const auto length = [](const proto::Vec3 &v) {
    return std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
  };
  const float fl = length(forward), rl = length(right);
  if (fl < 1e-4f || rl < 1e-4f || aspect <= 0.f || halfFov <= 0.f)
    return {};
  const proto::Vec3 f{forward.x / fl, forward.y / fl, forward.z / fl};
  const proto::Vec3 r{right.x / rl, right.y / rl, right.z / rl};
  // Up, in a right-handed world: right × forward.
  const proto::Vec3 u{r.y * f.z - r.z * f.y, r.z * f.x - r.x * f.z, r.x * f.y - r.y * f.x};
  const proto::Vec3 d{target.x - camera.x, target.y - camera.y, target.z - camera.z};
  const float depth = d.x * f.x + d.y * f.y + d.z * f.z;
  if (depth < 0.05f)
    return {}; // behind the camera, or in its lens
  const float tangent = std::tan(halfFov);
  const float tanH = vertical ? tangent * aspect : tangent;
  const float tanV = vertical ? tangent : tangent / aspect;
  const float nx = (d.x * r.x + d.y * r.y + d.z * r.z) / (depth * tanH);
  const float ny = (d.x * u.x + d.y * u.y + d.z * u.z) / (depth * tanV);
  ScreenPoint out;
  out.x = 0.5f + nx * 0.5f;
  out.y = 0.5f - ny * 0.5f;
  out.visible = std::abs(nx) <= 1.f && std::abs(ny) <= 1.f;
  return out;
}

std::uint32_t RoundedMetres(float distance) {
  if (!(distance > 0.f))
    return 0;
  const auto metres = static_cast<std::uint32_t>(std::lround(distance));
  // Beyond a kilometre the HUD writes one decimal of it.
  return metres < 1000 ? metres : (metres + 50) / 100 * 100;
}

float NameplateOpacity(float distance) {
  if (distance <= kNameplateFull)
    return 1.f;
  if (distance >= kNameplateGone)
    return 0.f;
  return (kNameplateGone - distance) / (kNameplateGone - kNameplateFull);
}

PlateLook NameplateLookOf(float distance, Nameplates mode) {
  switch (mode) {
  case Nameplates::Off:
    return {};
  case Nameplates::Near: {
    const auto opacity = NameplateOpacity(distance);
    return {opacity, opacity > 0.f ? 1.f : 0.f};
  }
  case Nameplates::Always:
    break;
  }
  if (!(distance > kNameplateFull)) // NaN too: up close
    return {1.f, 1.f};
  const auto far =
      std::clamp((distance - kNameplateFull) / (kNameplateFar - kNameplateFull), 0.f, 1.f);
  return {1.f + (kNameplateFarOpacity - 1.f) * far, 1.f + (kNameplateFarScale - 1.f) * far};
}

float StandingSignOpacity(Status status, float distance) {
  if (status != Status::Menu && status != Status::Remote && status != Status::Silent &&
      status != Status::Loading)
    return 0.f;
  return NameplateOpacity(distance);
}

bool SeatedPlateHidden(bool seated, bool inOurCar, float distance) {
  return seated && (inOurCar || !(distance >= kNameplateGone)); // NaN: near
}

bool MarkerHidden(bool plate, bool seated, bool inFrame, float distance) {
  return plate || (!seated && inFrame && !(distance >= kMarkerFace)); // NaN: near
}

bool LabelNamed(bool held, float x, std::string_view text, float aspect, bool named) {
  if (held)
    return false;
  if (!(x >= 0.f && x <= 1.f) || !(aspect > 0.f))
    return true; // not known: the game does not hold it, so it is in the frame
  float letters = 0.f;
  for (const char c : text) {
    const auto byte = static_cast<unsigned char>(c);
    if (byte < 0x80 || byte >= 0xC0)       // a letter's first byte
      letters += byte >= 0xE3 ? 2.f : 1.f; // Japanese, Korean, Chinese: as wide as two
  }
  const float half = letters * kLabelLetter * 0.5f * (16.f / 9.f) / aspect + kLabelMargin +
                     (named ? 0.f : kLabelSlack);
  return x >= half && x <= 1.f - half;
}

proto::Vec3 PlatePoint(const proto::Vec3 &feet, const proto::Vec3 &head, bool headKnown) {
  constexpr float kReach = 3.f; // a head is this near its body's origin
  const float x = head.x - feet.x, y = head.y - feet.y, z = head.z - feet.z;
  if (headKnown && x * x + y * y + z * z < kReach * kReach) // NaN: not read
    return {head.x, head.y, head.z + kPlateOverHead};
  return {feet.x, feet.y, feet.z + kPlateOverFeet};
}

void Flinch::Hit(float strength, const proto::Vec3 &direction, const proto::Vec3 &forward,
                 std::uint64_t nowUs) {
  strength = std::clamp(strength, 0.f, 1.f);
  // The least hit still shows.
  const float angle = kMaxAngle * (0.3f + 0.7f * strength);
  float along = -1.f, across = 0.f; // no direction: from the front
  const float length = std::sqrt(direction.x * direction.x + direction.y * direction.y);
  const float facing = std::sqrt(forward.x * forward.x + forward.y * forward.y);
  if (length > 1e-4f && facing > 1e-4f) {
    const float fx = forward.x / facing, fy = forward.y / facing;
    // Its right, in a right-handed world with Z up.
    const float rx = fy, ry = -fx;
    along = (direction.x * fx + direction.y * fy) / length;
    across = (direction.x * rx + direction.y * ry) / length;
  }
  // A hit travelling the way it faces (from behind) bends it forward.
  m_pitch = angle * along;
  m_roll = angle * across;
  m_atUs = nowUs;
  m_hit = true;
}

Lean Flinch::At(std::uint64_t nowUs) const {
  if (!Active(nowUs))
    return {};
  const float t = static_cast<float>(nowUs - m_atUs) / 1e6f;
  const float length = static_cast<float>(kLengthUs) / 1e6f;
  // Knocked at once, then a damped swing back to rest, ending at zero.
  const float envelope = std::exp(-6.f * t / length) * (1.f - t / length);
  const float swing = std::cos(kFrequency * t);
  return {m_pitch * envelope * swing, m_roll * envelope * swing};
}

std::vector<std::uint64_t> StatusSet(std::vector<std::uint64_t> records) {
  std::erase(records, std::uint64_t{0});
  std::ranges::sort(records);
  const auto [first, last] = std::ranges::unique(records);
  records.erase(first, last);
  if (records.size() > proto::kMaxStatusVisuals)
    records.resize(proto::kMaxStatusVisuals);
  return records;
}

StatusChange StatusDiff(std::span<const std::uint64_t> before,
                        std::span<const std::uint64_t> after) {
  StatusChange change;
  std::ranges::set_difference(after, before, std::back_inserter(change.started));
  std::ranges::set_difference(before, after, std::back_inserter(change.ended));
  return change;
}

bool IsFootstep(std::uint8_t stim) {
  return stim == kStimFootStepRegular || stim == kStimFootStepSprint;
}

bool IsLanding(std::uint8_t stim) {
  return stim == kStimLandingHard || stim == kStimLandingRegular || stim == kStimLandingVeryHard;
}

bool NoiseGate::ShouldSend(std::uint8_t stim, std::uint64_t nowUs) {
  if (stim >= kStimCount)
    return false;
  const bool step = IsFootstep(stim);
  const std::size_t slot = step ? kStimFootStepRegular : stim;
  const auto gap = step ? kFootstepGapUs : kGapUs;
  if (m_sent[slot] && nowUs - m_atUs[slot] < gap)
    return false;
  m_sent[slot] = true;
  m_atUs[slot] = nowUs;
  return true;
}
std::uint32_t WeaponMaterialMoves(std::uint64_t oldRight, std::uint64_t oldLeft,
                                  std::uint64_t right, std::uint64_t left) {
  const auto heldNow = [&](std::uint64_t id) { return id == right || id == left; };
  const auto heldBefore = [&](std::uint64_t id) { return id == oldRight || id == oldLeft; };
  std::uint32_t moves = 0;
  if (oldRight != 0 && !heldNow(oldRight))
    moves |= kWeaponOffRight;
  if (oldLeft != 0 && oldLeft != oldRight && !heldNow(oldLeft))
    moves |= kWeaponOffLeft;
  if (right != 0 && !heldBefore(right))
    moves |= kWeaponOnRight;
  if (left != 0 && left != right && !heldBefore(left))
    moves |= kWeaponOnLeft;
  return moves;
}

std::int32_t SeatDeathType(bool bike, bool passengerSeat, bool driverSeat, bool fighting) {
  if (bike || !passengerSeat)
    return kSeatDeathThrown;
  if (fighting)
    return driverSeat ? kSeatDeathDriverFighting : kSeatDeathThrown;
  return kSeatDeathSlumped;
}

bool UnreadLiesAsCopies(std::int32_t lastReaction, bool seated) {
  return !seated && lastReaction == proto::kReactionDeath;
}
bool FromMotion(Kind kind) {
  switch (kind) {
  case Kind::Draw:
  case Kind::Holster:
  case Kind::Hurt:
  case Kind::Down:
  case Kind::Up:
  case Kind::AbilityOn:
  case Kind::AbilityOff:
    return false;
  default:
    return true;
  }
}
} // namespace tandem::presence

namespace tandem::presence {
bool HeardLines::Heard(std::uint64_t line, std::uint64_t nowUs) const {
  return line != 0 && std::ranges::any_of(m_heard, [&](const auto &entry) {
           return entry.first == line && nowUs - entry.second < kWindowUs;
         });
}

bool HeardLines::First(std::uint64_t line, std::uint64_t nowUs) {
  if (line == 0)
    return false;
  if (Heard(line, nowUs))
    return false;
  std::erase_if(m_heard, [&](const auto &entry) {
    return entry.first == line || nowUs - entry.second >= kWindowUs;
  });
  if (m_heard.size() >= kMax)
    m_heard.erase(m_heard.begin());
  m_heard.emplace_back(line, nowUs);
  return true;
}

namespace {
// b's position in a's frame: a's rotation inverted on (b - a).
std::array<float, 3> InFrameOf(const BodyPose &a, const BodyPose &b) {
  const float n = std::sqrt(a.i * a.i + a.j * a.j + a.k * a.k + a.r * a.r);
  const float s = n > 0.f ? 1.f / n : 0.f;
  const float i = a.i * s, j = a.j * s, k = a.k * s, r = n > 0.f ? a.r * s : 1.f;
  const float dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z;
  // Rᵀ·d, R the quaternion's rotation matrix.
  return {(1 - 2 * (j * j + k * k)) * dx + 2 * (i * j + k * r) * dy + 2 * (i * k - j * r) * dz,
          2 * (i * j - k * r) * dx + (1 - 2 * (i * i + k * k)) * dy + 2 * (j * k + i * r) * dz,
          2 * (i * k + j * r) * dx + 2 * (j * k - i * r) * dy + (1 - 2 * (i * i + j * j)) * dz};
}

using Frames = std::vector<std::vector<std::array<float, 3>>>;

Frames FramesOf(std::span<const BodyPose> bodies) {
  Frames out(bodies.size(), std::vector<std::array<float, 3>>(bodies.size()));
  for (std::size_t a = 0; a < bodies.size(); ++a)
    for (std::size_t b = 0; b < bodies.size(); ++b)
      out[a][b] = InFrameOf(bodies[a], bodies[b]);
  return out;
}

bool Near(const std::array<float, 3> &p, const std::array<float, 3> &q) {
  const float dx = p[0] - q[0], dy = p[1] - q[1], dz = p[2] - q[2];
  return dx * dx + dy * dy + dz * dz < kBodyMatchM * kBodyMatchM;
}

// How many ordered pairs of the copy's bodies hold each other as the owner's
// bodies `keep` names do.
int HeldPairs(const Frames &owner, const Frames &copy, std::span<const std::size_t> keep) {
  int held = 0;
  for (std::size_t a = 0; a < keep.size(); ++a)
    for (std::size_t b = 0; b < keep.size(); ++b)
      if (a != b && Near(copy[a][b], owner[keep[a]][keep[b]]))
        ++held;
  return held;
}
} // namespace

std::optional<std::vector<std::size_t>> MatchBodies(std::span<const BodyPose> owner,
                                                    std::span<const BodyPose> copy,
                                                    std::span<const std::size_t> cut) {
  const auto n = owner.size(), m = copy.size();
  if (m == 0 || m > n || n - m > kMaxMissingBodies)
    return std::nullopt;
  std::vector<std::size_t> keep(m);
  if (m == n) {
    for (std::size_t a = 0; a < m; ++a)
      keep[a] = a;
    return keep;
  }
  const auto ours = FramesOf(owner);
  const auto theirs = FramesOf(copy);
  // Every drop of n - m of the owner's indices, as a mask, in order.
  std::vector<bool> dropped(n, false);
  std::fill(dropped.end() - static_cast<std::ptrdiff_t>(n - m), dropped.end(), true);
  int best = -1, second = -1;
  std::vector<std::size_t> bestKeep;
  do {
    for (std::size_t i = 0, a = 0; i < n; ++i)
      if (!dropped[i])
        keep[a++] = i;
    const int held = HeldPairs(ours, theirs, keep);
    if (held > best) {
      second = best;
      best = held;
      bestKeep = keep;
    } else if (held > second) {
      second = held;
    }
  } while (std::next_permutation(dropped.begin(), dropped.end()));
  if (best + 2 < static_cast<int>(m))
    return std::nullopt;
  if (best > second)
    return bestKeep;
  // A tie: the known cut's drop, when it is one of the best.
  if (cut.size() != n - m || std::ranges::any_of(cut, [&](std::size_t i) { return i >= n; }))
    return std::nullopt;
  keep.clear();
  for (std::size_t i = 0; i < n; ++i)
    if (!std::ranges::contains(cut, i))
      keep.push_back(i);
  if (keep.size() != m || HeldPairs(ours, theirs, keep) != best)
    return std::nullopt;
  return keep;
}

std::vector<std::size_t> CutBodies(std::size_t bodies, std::uint32_t limbs, std::size_t missing) {
  // By limb, up to the head: a clean cut's.
  static const std::vector<std::size_t> kClean[] = {{16, 20}, {17, 21}, {7, 18}, {8, 19}, {}};
  constexpr std::uint32_t kRightLeg = 1u << 3;
  if (bodies != kHumanBodies || limbs >> std::size(kClean))
    return {};
  std::vector<std::size_t> out;
  for (std::size_t limb = 0; limb < std::size(kClean); ++limb)
    if (limbs >> limb & 1)
      out.insert(out.end(), kClean[limb].begin(), kClean[limb].end());
  // One fewer: the right leg cut at the foot.
  if (out.size() == missing + 1 && (limbs & kRightLeg))
    std::erase(out, 8u);
  if (out.size() != missing)
    return {};
  std::ranges::sort(out);
  return out;
}

float OffBy(float dx, float dy, float dz) {
  return std::max(std::sqrt(dx * dx + dy * dy + dz * dz), 2.f * std::fabs(dz));
}

bool MayMoveBody(float metres, bool inView, float off) {
  return !inView || !(metres < kSettleUnseen) || off > kSettleOff;
}

SettleStep SettleBody(float metres, bool inView, int tries, float since, float off) {
  if (!(metres >= 0.f && metres <= kSettleReach) || (since >= 0.f && since < kSettleEvery))
    return SettleStep::Wait;
  if (metres >= kSettleUnseen)
    return SettleStep::TryFar;
  if (tries >= kSettleTries)
    return SettleStep::Fail;
  return MayMoveBody(metres, inView, off) ? SettleStep::Try : SettleStep::Wait;
}

void SeenRests::Asked(proto::NpcId npc) {
  if (m_asked.size() >= kMax && !m_asked.contains(npc))
    m_asked.erase(m_asked.begin());
  m_asked[npc] = {};
}

void SeenRests::Heard(const proto::CorpseSeen &seen, std::uint64_t nowUs) {
  const auto it = m_asked.find(seen.npc);
  if (it == m_asked.end() || seen.bodies.empty())
    return;
  auto &asking = it->second;
  if (!asking.seen)
    asking.firstUs = nowUs;
  if (!asking.seen || seen.player < asking.seen->player)
    asking.seen = seen;
}

std::optional<proto::CorpsePose> SeenRests::Take(proto::NpcId npc, std::uint64_t nowUs) {
  const auto it = m_asked.find(npc);
  if (it == m_asked.end() || !it->second.seen || nowUs - it->second.firstUs < kSeenWaitUs)
    return std::nullopt;
  const auto rest = proto::RestOf(*it->second.seen);
  m_asked.erase(it);
  return rest;
}
} // namespace tandem::presence
