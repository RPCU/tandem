#pragma once

// The car our V rides in that another game drives, moved where the engine
// moves the vehicles it drives itself, and the camera read where the frame
// is drawn (docs/architecture/vehicles.md, "The ride's frame"; research
// vehicles.md §13.451).
//
// A frame runs its update groups one after another (research re.md
// §13.229): PreBuckets (3), the buckets (4: Vehicle, then Character, then
// AttachedObject, each through its stages), PostBuckets (5, our script
// tick), CameraUpdate (6) … PreRenderUpdate (11). The engine's own movers
// run in PreBuckets (`vehicleMoveSystem/Update`, `TransformAnimator/OnTick`):
// what is mounted to them (V, a driver, the camera on V's head) is placed in
// the buckets after them, in the same frame. Our script tick moves a copy in
// PostBuckets, after the buckets placed V in it against the copy's last
// frame. The early move (a test switch, off by default) moves that one car
// in PreBuckets instead, from an update of ours registered there; the
// script's move skips it in the frames it was moved early.
//
// The camera watch (a test switch) reads, in PreRenderUpdate, the active
// camera and the car V is mounted to, and puts each frame's camera in the
// car's frame: how far a point of the car a metre ahead of the camera moves
// on the screen from one frame to the next (the dashboard against the
// camera), logged every 10 s as `ride camera: …`.
//
// The updates are registered by a game system of ours (TandemRideFrame, a
// RedLib IGameSystem, as Codeware's own) through the engine's registrar,
// address-library hash 4259268103 (UpdateRegistrar's RegisterGroupUpdate),
// found with engine::Find: missing, the feature "ride frame" is off, and
// the script moves the car as before.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// The world step of the frame's PreBuckets (FrameInfo.deltaTime), 0 before
// our update ran: the ride record's column. Any thread.
float LastWorldStep();
// (test: the ride record) FrameInfo.details of the frame's PreBuckets: its
// step (s) and dilation (RED4ext's FrameDetailedInfo, assumed the
// undilated step and the time dilation), NaN when none or not recording.
// Any thread.
void LastFrameDetails(float &step, float &dilation);

// The engine's own undilated time this frame (GetEngineTime's step, in
// seconds), read in our PreBuckets update, and the engine frame
// (Runtime::EngineFrame) it was read in: what a car copy moves by
// (Runtime::VehicleOf). False: not read this frame or the one before, or
// the feature "engine time" is off. On a normal frame it is the world's step to the
// microsecond; in slow motion the real time; held as the world's in a
// freeze (riderec-61, -62). Any thread.
bool EngineStep(float &seconds, std::uint64_t engineFrame);
// (test: the ride record) The last engine step read (s), NaN before any or
// with the feature off. Any thread.
float LastEngineStep();

// The startup check (access.cpp): the registrar's address; on when found.
// And the engine time (GameInstance.GetEngineTime, EngineTime.ToDouble by
// RTTI): on when both are there and ToDouble is linear in the ticks.
void CheckRideFrame();

// (test: "vehicle ride early on|off") the early move asked for; false when
// it cannot run (the feature off, or no update of ours has run yet).
bool AskRideEarly(bool on);
bool RideEarlyAsked();
// The script, every tick: the car our V rides in that another game drives,
// held kinematic and moved by the script this tick, and its owner (a null
// car: none). The next PreBuckets moves it to where Runtime::VehicleOf says
// then, only if it was asked in the tick just before (a car no longer asked,
// deleted, released or unseated in between is left alone). Any thread.
void RideEarlyFor(const RED4ext::Handle<RED4ext::ent::Entity> &car, std::uint32_t owner);
// Whether this frame's PreBuckets moved this car: the script does not move it
// again in its tick.
bool RideMovedEarly(const RED4ext::ent::Entity *car);
// How far x, y, z is from where this frame's PreBuckets moved this car; -1
// when it did not move it this frame. The script's move error with the early
// move on: the body against the early move's own target, not the last tick's.
float RideEarlyMiss(const RED4ext::ent::Entity *car, float x, float y, float z);
// `ride early: on, N moved, skipped: …` since the switch was set.
std::string RideEarlyReport();

// (test: "vehicle camera watch on|off") the camera watch; false when it
// cannot run. RideCameraCar: the car to read it against, every tick (null:
// on foot, nothing read).
bool WatchRideCamera(bool on);
void RideCameraCar(const RED4ext::Handle<RED4ext::ent::Entity> &car);
// The script's move of a car (TandemWheels.Move) to x, y, z, counted when it
// is the watched one: the camera watch's moves per drawn frame. Any thread.
void CountScriptMove(const RED4ext::ent::Entity *car, float x, float y, float z);
// (test: "vehicle camera dump [N]") the next N drawn frames (60 by default)
// one line each, `ride dump: …`: the camera and our V in the car along,
// across and up, the car's speed and acceleration, where it is drawn less
// the last move's target, its rigid body and runtime data less where it is
// drawn. False: the watch is off.
bool DumpRideCamera(std::int32_t frames);
// The last window's line (`ride camera: …`), "" before the first.
std::string RideCameraReport();
} // namespace tandem::plugin::engine
