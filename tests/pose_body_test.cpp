// What the pose stream draws, checked as a body (docs/architecture/presence.md,
// "Pose rules"): a pose sent, put on the third-person rig as the plugin puts
// it (pose::WriteOnto), its bones placed by forward kinematics, and the rules
// a body obeys: the gun in the hand, joints that bend as joints do, two hands,
// feet near the ground, the head up, the same body on both sides.
//
// The rigs: docs/research/data/body-rest-2.51.tsv. The poses: made up here;
// the game's own clips when TANDEM_CLIPS names a file of them
// (tools/archive/anims.py clips), never in this repository.

#include "tandem/pillion.hpp"
#include "tandem/pose.hpp"
#include "tandem/presence.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

using namespace tandem;
using pose::kBones;

namespace {
constexpr float kPi = 3.14159265f;

std::size_t Bone(std::string_view name) {
  const int i = pose::BoneIndex(name);
  REQUIRE(i >= 0);
  return static_cast<std::size_t>(i);
}

struct Transform {
  float translation[3]{};
  float rotation[4]{0, 0, 0, 1};
};
using Local = std::array<Transform, kBones>;

proto::Vec3 At(const Transform &t) {
  return {t.translation[0], t.translation[1], t.translation[2]};
}
proto::Quat Turn(const Transform &t) {
  return {t.rotation[0], t.rotation[1], t.rotation[2], t.rotation[3]};
}
void SetTurn(Transform &t, const proto::Quat &q) {
  t.rotation[0] = q.i, t.rotation[1] = q.j, t.rotation[2] = q.k, t.rotation[3] = q.r;
}

proto::Vec3 operator+(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.x + b.x, a.y + b.y, a.z + b.z};
}
proto::Vec3 operator-(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.x - b.x, a.y - b.y, a.z - b.z};
}
float Length(const proto::Vec3 &v) { return std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z); }
float Dot(const proto::Vec3 &a, const proto::Vec3 &b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
proto::Vec3 Turned(const proto::Quat &q, const proto::Vec3 &v) {
  const auto r = pose::Multiply(pose::Multiply(q, {v.x, v.y, v.z, 0.f}), pose::Conjugate(q));
  return {r.i, r.j, r.k};
}
proto::Quat About(const proto::Vec3 &axis, float angle) {
  const float s = std::sin(angle / 2.f) / Length(axis);
  return {axis.x * s, axis.y * s, axis.z * s, std::cos(angle / 2.f)};
}
// The shortest turn from one direction to another.
proto::Quat Toward(const proto::Vec3 &from, const proto::Vec3 &to) {
  const proto::Vec3 axis{from.y * to.z - from.z * to.y, from.z * to.x - from.x * to.z,
                         from.x * to.y - from.y * to.x};
  if (Length(axis) < 1e-6f)
    return {};
  return About(axis, std::atan2(Length(axis), Dot(from, to)));
}

// The body in model space (X right, Y forward, Z up).
struct Body {
  std::array<proto::Vec3, kBones> at{};
  std::array<proto::Quat, kBones> turn{};
  const proto::Vec3 &operator[](std::string_view name) const { return at[Bone(name)]; }
};
Body Place(const Local &local) {
  Body body;
  for (std::size_t i = 0; i < kBones; ++i) {
    const int parent = pose::kParents[i];
    if (parent < 0) {
      body.at[i] = At(local[i]);
      body.turn[i] = pose::Normalized(Turn(local[i]));
      continue;
    }
    const auto p = static_cast<std::size_t>(parent);
    body.at[i] = body.at[p] + Turned(body.turn[p], At(local[i]));
    body.turn[i] = pose::Normalized(pose::Multiply(body.turn[p], Turn(local[i])));
  }
  return body;
}

struct Rig {
  Local rest{};
  pose::BodyRest body;
};
Rig ReadRig(const std::string &which) {
  std::ifstream file(TANDEM_SOURCE_DIR "/docs/research/data/body-rest-2.51.tsv");
  REQUIRE(file.good());
  Rig rig;
  std::size_t found = 0;
  for (std::string line; std::getline(file, line);) {
    if (line.empty() || line[0] == '#')
      continue;
    std::istringstream in(line);
    std::string body, bone, parent;
    in >> body >> bone >> parent;
    if (body != which)
      continue;
    auto &t = rig.rest[Bone(bone)];
    for (float &v : t.translation)
      in >> v;
    for (float &v : t.rotation)
      in >> v;
    REQUIRE(!in.fail());
    const int p = pose::kParents[Bone(bone)];
    CHECK(parent ==
          (p < 0 ? std::string("-") : std::string(pose::kBoneNames[static_cast<std::size_t>(p)])));
    ++found;
  }
  REQUIRE(found == kBones);
  const auto rest = Place(rig.rest);
  rig.body.hips = rest["Hips"].z;
  for (std::size_t side = 0; side < 2; ++side) {
    const auto hand = static_cast<std::size_t>(pose::kParents[pose::kWeapons[side]]);
    rig.body.grip[side] =
        pose::LocalOffset(rest.at[hand], rest.turn[hand], rest.at[pose::kWeapons[side]]);
  }
  return rig;
}

// ---- the rules ----
// Their limits: 2939 frames of the game's clips (seats, bikes, rifles and
// pistols on foot) keep within them; the widest are a climb into a seat (feet
// 0.11 m over the hips) and a dodge (the head 0.04 m over the chest),
// and a pistol held in both hands (0.014 m between the bones, the
// woman's rig: hands do meet, only one place for both is a fault).

struct Holds {
  bool onFoot = true; // its feet carry it
  bool gun = true;    // a weapon drawn in the right hand
};
// How far a weapon's bone may sit off its hand: the rest grip is 0.10 m, V's
// own seat clips up to 0.12 m, a body clip that parks it 0.15 m and more.
constexpr float kGripMax = 0.14f;

float Bend(const Body &body, std::string_view a, std::string_view b, std::string_view c) {
  const auto u = body[b] - body[a], v = body[c] - body[b];
  return std::acos(std::clamp(Dot(u, v) / (Length(u) * Length(v)), -1.f, 1.f)) * 180.f / kPi;
}

std::vector<std::string> Broken(const Body &body, const Holds &holds) {
  std::vector<std::string> out;
  const auto say = [&](const std::string &what, float value) {
    out.push_back(what + " " + std::to_string(value));
  };
  if (holds.gun)
    if (const float off = Length(body["WeaponRight"] - body["RightHand"]); off > kGripMax)
      say("the gun off its hand, m:", off);
  for (const std::string side : {"Left", "Right"}) {
    if (const float bend = Bend(body, side + "Arm", side + "ForeArm", side + "Hand"); bend > 160.f)
      say(side + " elbow folded, degrees:", bend);
    if (const float bend = Bend(body, side + "UpLeg", side + "Leg", side + "Foot"); bend > 160.f)
      say(side + " knee folded, degrees:", bend);
    if (const float over = body[side + "Foot"].z - body["Hips"].z; over > 0.15f)
      say(side + " foot over the hips, m:", over);
  }
  if (const float apart = Length(body["LeftHand"] - body["RightHand"]); apart < 0.005f)
    say("both hands at one place, m:", apart);
  if (const float up = body["Head"].z - body["Spine3"].z; up < 0.f)
    say("the head not over the chest, m:", up);
  if (holds.onFoot) {
    const float low = std::min(body["LeftFoot"].z, body["RightFoot"].z);
    if (low < -0.05f || low > 0.30f)
      say("the lower foot off the ground, m:", low);
  }
  return out;
}
std::string Joined(const std::vector<std::string> &lines) {
  std::string out;
  for (const auto &line : lines)
    out += line + "; ";
  return out;
}

// ---- a pose sent and drawn ----

struct Source { // what the sender reads: V's body, model space
  std::array<proto::Quat, kBones> model{};
  proto::Vec3 hips{};
};
Source SourceOf(const Body &body) { return {body.turn, body[std::string_view("Hips")]}; }

// The puppet's body once the pose is on it. `graph`: what its own graph
// sampled (its seat clip's weapon bones with it).
Body Drawn(const Source &source, float sourceHips, const Rig &rig, Local graph, pose::Onto onto,
           const pose::OwnLengths &own = {}) {
  const auto sent = pose::Pack(pose::FromModel(source.model, source.hips, sourceHips));
  const auto got = pose::Unpack(sent);
  REQUIRE(got.has_value());
  pose::WriteOnto(
      *got, rig.body, onto, [&](std::size_t i) -> Transform & { return graph[i]; }, own);
  return Place(graph);
}

pillion::Body BonesOf(const Rig &rig) {
  pillion::Body body{.hips = rig.body.hips};
  for (std::size_t i = 0; i < kBones; ++i) {
    body.offset[i] = At(rig.rest[i]);
    body.rest[i] = Turn(rig.rest[i]);
  }
  return body;
}

// The body behind a bike's rider: the rider's pose, sat behind.
Source Behind(const Source &rider, const Rig &rig) {
  const auto body = BonesOf(rig);
  auto pose = pose::FromModel(rider.model, rider.hips, rig.body.hips);
  pillion::SitBehind(pose, body, {0.f, -0.45f, 0.08f}, 1.f);
  return {pose::ToModel(pose),
          {pose.hips.x * rig.body.hips, pose.hips.y * rig.body.hips, pose.hips.z * rig.body.hips}};
}

// ---- made-up poses ----

void Aim(Local &local, std::string_view bone, std::string_view child, const proto::Vec3 &to) {
  // `bone` turned so that `child` lies toward `to` from it, model space.
  const auto body = Place(local);
  const auto turn = Toward(body[child] - body[bone], to);
  const auto i = Bone(bone);
  const auto parent = body.turn[static_cast<std::size_t>(pose::kParents[i])];
  SetTurn(local[i], pose::Normalized(pose::Multiply(pose::Conjugate(parent),
                                                    pose::Multiply(turn, body.turn[i]))));
}
Local Standing(const Rig &rig) {
  auto local = rig.rest;
  for (const std::string side : {"Left", "Right"}) {
    Aim(local, side + "Arm", side + "ForeArm", {side == "Left" ? -0.2f : 0.2f, 0.f, -1.f});
    Aim(local, side + "ForeArm", side + "Hand", {0.f, 0.3f, -1.f});
  }
  return local;
}
void Seat(Local &local) {
  for (const std::string side : {"Left", "Right"}) {
    Aim(local, side + "UpLeg", side + "Leg", {side == "Left" ? -0.1f : 0.1f, 1.f, 0.1f});
    Aim(local, side + "Leg", side + "Foot", {0.f, 0.5f, -1.f});
  }
  local[static_cast<std::size_t>(pose::kHips)].translation[2] = 0.45f;
}
void AimGun(Local &local) { // both hands forward at the shoulders' height
  Aim(local, "RightArm", "RightForeArm", {0.f, 1.f, -0.3f});
  Aim(local, "RightForeArm", "RightHand", {-0.2f, 1.f, 0.1f});
  Aim(local, "LeftArm", "LeftForeArm", {0.2f, 1.f, -0.4f});
  Aim(local, "LeftForeArm", "LeftHand", {0.7f, 1.f, 0.1f});
}
// The weapon bone where the game's own passenger clip parks it
// (ma_sport1_passenger_r `idle`: research animation.md §13.650).
constexpr float kParked[3] = {0.13f, 0.37f, 0.17f};
void Park(Local &graph) {
  for (int axis = 0; axis < 3; ++axis)
    graph[pose::kWeapons[1]].translation[axis] = kParked[axis];
}
} // namespace

TEST_CASE("the weapon bones are the table's") {
  CHECK(pose::kBoneNames[pose::kWeapons[0]] == "WeaponLeft");
  CHECK(pose::kBoneNames[pose::kWeapons[1]] == "WeaponRight");
}

TEST_CASE("the body rules hold on each rig, standing, aiming and seated") {
  for (const std::string which : {"man", "woman"}) {
    CAPTURE(which);
    const auto rig = ReadRig(which);
    auto standing = Standing(rig);
    CHECK_MESSAGE(Broken(Place(standing), {}).empty(), Joined(Broken(Place(standing), {})));
    AimGun(standing);
    CHECK_MESSAGE(Broken(Place(standing), {}).empty(), Joined(Broken(Place(standing), {})));
    auto seated = Standing(rig);
    Seat(seated);
    const Holds sits{.onFoot = false};
    CHECK_MESSAGE(Broken(Place(seated), sits).empty(), Joined(Broken(Place(seated), sits)));
  }
}

TEST_CASE("the same body on both sides of the stream, on either rig") {
  const auto man = ReadRig("man"), woman = ReadRig("woman");
  for (const auto *from : {&man, &woman})
    for (const auto *to : {&man, &woman})
      for (const bool seated : {false, true}) {
        auto local = Standing(*from);
        AimGun(local);
        if (seated)
          Seat(local);
        const auto v = Place(local);
        const auto drawn = Drawn(SourceOf(v), from->body.hips, *to, to->rest,
                                 seated ? pose::Onto::Seated : pose::Onto::Foot);
        const auto broken = Broken(drawn, {.onFoot = !seated});
        CHECK_MESSAGE(broken.empty(), Joined(broken));
        // One rig: every joint where V has it. The other's lengths: near.
        const float near = from == to ? 0.005f : 0.12f;
        for (std::size_t bone = 0; bone < kBones; ++bone)
          CHECK(Length(drawn.at[bone] - v.at[bone]) < near);
      }
}

TEST_CASE("a seated partner's gun is in its hand, wherever its own seat clip parks it") {
  // gunfight-29, 2026-12-23: 0.42 m beside the hand.
  const auto rig = ReadRig("man");
  auto v = Standing(rig);
  AimGun(v);
  Seat(v);
  auto graph = rig.rest;
  Park(graph);
  for (const auto onto : {pose::Onto::Seated, pose::Onto::SeatedOwnHips}) {
    const auto drawn = Drawn(SourceOf(Place(v)), rig.body.hips, rig, graph, onto);
    const auto broken = Broken(drawn, {.onFoot = false});
    CHECK_MESSAGE(broken.empty(), Joined(broken));
    CHECK(Length(drawn["WeaponRight"] - drawn["RightHand"]) ==
          doctest::Approx(Length(rig.body.grip[1])).epsilon(0.01));
  }
  // On foot, and on a scene's actor, the body's own graph holds the gun: its
  // weapon bones stay where it put them, turned as the pose says.
  for (const auto onto : {pose::Onto::Foot, pose::Onto::Actor}) {
    auto kept = graph;
    pose::Pose pose;
    pose.local[pose::kWeapons[1]] = About({0, 0, 1}, 0.5f);
    pose::WriteOnto(pose, rig.body, onto, [&](std::size_t i) -> Transform & { return kept[i]; });
    for (const auto bone : pose::kWeapons)
      CHECK(Length(At(kept[bone]) - At(graph[bone])) == 0.f);
    CHECK(pose::Angle(Turn(kept[pose::kWeapons[1]]), pose.local[pose::kWeapons[1]]) < 1e-3f);
  }
  // The rule sees the fault: the clip's weapon bone left as it is.
  const auto parked = Drawn(SourceOf(Place(v)), rig.body.hips, rig, graph, pose::Onto::Foot);
  CHECK(Length(parked["WeaponRight"] - parked["RightHand"]) ==
        doctest::Approx(0.42f).epsilon(0.02));
  CHECK_FALSE(Broken(parked, {.onFoot = false}).empty());
}

TEST_CASE("a V aiming from a seat: the hand and its gun where V's own arms have them") {
  // V's shadow arms rest on the door; its own hold and aim the gun.
  const auto rig = ReadRig("man");
  auto shadow = Standing(rig);
  Seat(shadow);
  auto own = shadow;
  AimGun(own);
  const auto view = Place(own);
  auto source = SourceOf(Place(shadow));
  pose::AimArms(source.model, view.turn, 1.f);
  const auto drawn = Drawn(source, rig.body.hips, rig, rig.rest, pose::Onto::Seated);
  for (const auto *bone : {"RightHand", "WeaponRight", "LeftHand"})
    CHECK(Length(drawn[bone] - view[bone]) < 0.01f);
  // Without V's own arms the hand is nowhere near.
  const auto resting =
      Drawn(SourceOf(Place(shadow)), rig.body.hips, rig, rig.rest, pose::Onto::Seated);
  CHECK(Length(resting["RightHand"] - view["RightHand"]) > 0.3f);
}

TEST_CASE(
    "a nameplate hangs over the drawn head; two metres up, over a seated one, it would float") {
  for (const std::string which : {"man", "woman"}) {
    CAPTURE(which);
    const auto rig = ReadRig(which);
    auto local = Standing(rig);
    for (const bool seated : {false, true}) {
      CAPTURE(seated);
      if (seated)
        Seat(local);
      const auto head = Place(local)["Head"]; // the bone: the skull's base
      const float over = presence::PlatePoint({}, head, true).z - head.z;
      CHECK(over > 0.2f);
      CHECK(over < 0.45f);
      // The head not read: right over a standing body, a metre too high over
      // a seated one (ride-4 and gunfight, 2026-12-23, #1070), which is why
      // a V in a car has its plate on the car.
      const float fallback = presence::PlatePoint({}, {}, false).z - head.z;
      CHECK(fallback > (seated ? 0.7f : 0.1f));
      CHECK(fallback < (seated ? 1.5f : 0.6f));
    }
  }
}

TEST_CASE("a passenger sat behind a rider is a body too") {
  for (const std::string which : {"man", "woman"}) {
    CAPTURE(which);
    const auto rig = ReadRig(which);
    auto rider = Standing(rig);
    AimGun(rider); // both arms forward, as on handlebars
    Seat(rider);
    const auto offset = BonesOf(rig).offset;
    const auto drawn = Drawn(Behind(SourceOf(Place(rider)), rig), rig.body.hips, rig, rig.rest,
                             pose::Onto::Seated, {.offset = &offset, .weight = 1.f});
    const auto broken = Broken(drawn, {.onFoot = false});
    CHECK_MESSAGE(broken.empty(), Joined(broken));
  }
}

TEST_CASE("behind a rider every bone under the hips goes to its own length, by the hold") {
  // The clip V is held on there shortens the spine by up to 0.12 m a bone.
  const auto rig = ReadRig("man");
  const auto offset = BonesOf(rig).offset;
  auto graph = rig.rest;
  const auto spine = Bone("Spine2"), root = static_cast<std::size_t>(pose::kRoot);
  graph[spine].translation[0] -= 0.12f;
  graph[root].translation[0] += 0.12f; // not under the hips: never moved
  const auto off = [&](float weight, pose::Onto onto) {
    auto drawn = graph;
    pose::WriteOnto(pose::Pose{}, rig.body, onto,
                    [&](std::size_t i) -> Transform & { return drawn[i]; },
                    {.offset = &offset, .weight = weight});
    CHECK(Length(At(drawn[root]) - At(graph[root])) == 0.f);
    return Length(At(drawn[spine]) - offset[spine]);
  };
  for (const auto onto : {pose::Onto::Seated, pose::Onto::Foot}) {
    CHECK(off(0.f, onto) == doctest::Approx(0.12f).epsilon(0.001));
    CHECK(off(0.5f, onto) == doctest::Approx(0.06f).epsilon(0.001));
    CHECK(off(1.f, onto) < 1e-5f);
    CHECK(off(2.f, onto) < 1e-5f);
  }
}

TEST_CASE("the game's own clips obey the body rules once streamed") {
  const char *path = std::getenv("TANDEM_CLIPS");
  if (!path)
    return; // opt-in: the clips are the game's
  std::ifstream file(path);
  REQUIRE(file.good());
  const std::array rigs{ReadRig("man"), ReadRig("woman")};
  std::size_t frames = 0;
  std::string last;
  for (std::string line; std::getline(file, line); ++frames) {
    std::istringstream in(line);
    std::string clip;
    float time = 0.f, off[2]{};
    Source source;
    in >> clip >> time >> source.hips.x >> source.hips.y >> source.hips.z;
    for (auto &q : source.model)
      in >> q.i >> q.j >> q.k >> q.r;
    in >> off[0] >> off[1];
    REQUIRE(!in.fail());
    const bool seated = clip.find("passenger") != std::string::npos ||
                        clip.find("driver") != std::string::npos ||
                        clip.find("bike") != std::string::npos;
    for (const auto &rig : rigs) {
      auto graph = rig.rest;
      graph[pose::kWeapons[1]].translation[0] = off[1]; // as far off as the clip has it
      graph[pose::kWeapons[1]].translation[1] = graph[pose::kWeapons[1]].translation[2] = 0.f;
      const auto drawn =
          Drawn(source, rig.body.hips, rig, graph, seated ? pose::Onto::Seated : pose::Onto::Foot);
      auto broken = Broken(drawn, {.onFoot = false});
      if (clip.find("bike") != std::string::npos)
        for (const auto &line :
             Broken(Drawn(Behind(source, rig), rig.body.hips, rig, graph, pose::Onto::Seated),
                    {.onFoot = false}))
          broken.push_back("sat behind: " + line);
      if (!broken.empty() && clip != last) {
        MESSAGE(clip, " at ", time, " s: ", Joined(broken));
        last = clip;
      }
      CHECK(broken.empty());
    }
  }
  MESSAGE(frames, " frames of the game's clips");
  CHECK(frames > 0);
}
