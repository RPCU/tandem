#pragma once

// A V's remote view (docs/architecture/remote-views.md; engine facts:
// research/engine/devices.md §13.182): the rules of scripts/tandem/RemoteView.reds
// and its callers, as functions of what the game says. The scripts read the
// game into these values, ask (plugin/src/remote_view_natives.cpp,
// `TandemRemoteRules`) and act on the answer. Floats are the script's
// `Float`. Pure: any thread may call them.

#include "tandem/activity.hpp"
#include "tandem/protocol.hpp"

#include <cstdint>
#include <map>

namespace tandem::remote_views {
// The Seat slot that says its player drives its own car remotely (no seat of
// its in it: its body is on foot; proto::Seat).
inline constexpr const char *kRemoteSlot = "tandemRemote";

// No remote view (a RemoteSort otherwise, proto::RemoteSort).
inline constexpr std::int32_t kNone = -1;

// A Vector4 as the script holds it (W: 0 none, for a view).
struct Point {
  float x{}, y{}, z{}, w{};
  friend bool operator==(const Point &, const Point &) = default;
};

// What our V controls, from what the game says it holds: the takeover's
// controlled object (`held`, and whether it is a SurveillanceCamera or a
// SecurityTurret), else the car it drives remotely (`car`), else a partner's
// eyes it looks through (`optics`, tandem/optics.hpp). kNone: none.
std::int32_t SortOf(bool held, bool camera, bool turret, bool car, bool optics);

// The takeover's own NoCameraControl (`noCameraControl`: the record is
// GameplayRestriction.NoCameraControl) is our V's remote view, not the
// story's body mode: a held device's (not a car's), unless a quest holds the
// takeover (`quest`). Through a partner's optics our V is held still too
// (`noMovement`: GameplayRestriction.NoMovement), its own as well.
bool IsOwnRestriction(bool noCameraControl, bool noMovement, bool on, std::int32_t sort,
                      bool quest);

// Where a V's time bubble is: its remote view while it has one (`on`), else
// its body.
Point Centre(bool on, Point view, Point body);

// The other players' activities (TandemActivity.Others' source: one per
// player, in player order).
using Others = std::map<proto::PlayerId, proto::Activity>;

// Another player's remote view: its sort (kNone: none).
std::int32_t SortOf(const Others &others, proto::PlayerId player);
// Where it is (W 0: none, or a view at the origin: not said).
Point ViewOf(const Others &others, proto::PlayerId player);
// Where its time bubble is: its view while it says one, else `body`.
Point CentreOf(const Others &others, proto::PlayerId player, Point body);

// A player sits in a vehicle (its Seat names one: `inVehicle`), not one it
// drives remotely (`remoteSlot`: the slot kRemoteSlot, its body on foot).
bool Seated(bool inVehicle, bool remoteSlot);

// Who drives this shared vehicle remotely (`traffic` its id; 0: nobody, or
// no shared vehicle): the first other player whose view names it.
proto::PlayerId RemoteDriverOf(const Others &others, std::uint32_t traffic);

// Whose a car is for a takeover (0: ours to take): out of a session
// (`you` 0) nobody's; else its copy's owner (`copyOwner`), else who drives
// it remotely (`remoteDriver`).
proto::PlayerId TakenBy(proto::PlayerId you, proto::PlayerId copyOwner,
                        proto::PlayerId remoteDriver);

// A refused takeover's words: the refusing player's own car ("NAME's car",
// Remote-CarTheirs: we hold its copy and nobody of ours owns it), else
// another V drives it (Remote-CarBusy).
bool RefusedTheirs(proto::PlayerId player, proto::PlayerId copyOwner, proto::PlayerId carOwner);

// The car our V drives remotely is a car of ours (our car to the others, no
// seat of ours in it): not a copy (`copyOwner` 0), not a shared world vehicle
// (`shared` 0), and our player vehicle or one our V took (`taken`).
bool OurOwnCar(proto::PlayerId copyOwner, std::uint32_t shared, bool playerVehicle, bool taken);

// Our remote view sampled (four times a second), against the last sample:
// what changed and what is logged.
enum class Change : std::int32_t {
  Same = 0,    // the same sort and object
  Store = 1,   // changed, nothing to say (none before, none now)
  Viewing = 2, // a new view: "remote: our V ..."
  Back = 3,    // out of a view: "remote: our V is back in its body"
};
Change Changed(std::int32_t lastSort, bool sameObject, bool on, std::int32_t sort);

// A held device that is no sensor device (`sensor`) has no aim to share:
// registered (held device unshared) once per object (`said`: already for
// this one).
bool SayUnshared(bool on, std::int32_t sort, bool sensor, bool said);

// Our remote view as an Activity (Activities.reds SampleOurs): said again
// when anything but its place changed, or when it moved 8 m (`moved`, a car
// driven) since it was last said.
inline constexpr float kResendMetres = 8.0f;
enum class Say : std::int32_t {
  Hold = 0, // as said
  Again = 1,
  New = 2, // a new view (none before, or another device): logged
};
Say SayView(std::int32_t lastKind, std::int32_t lastEntry, std::int32_t entry,
            std::uint64_t lastDevice, std::uint64_t device, std::uint32_t lastTraffic,
            std::uint32_t traffic, float moved);

// The factor our V is slowed by in another V's bubble: none while it is
// dead or mounted in a vehicle (`still`), nor in a remote view (`remote`:
// the camera, turret or car it acts through has no time of its own).
float SelfFactor(float factor, bool still, bool remote);
} // namespace tandem::remote_views
