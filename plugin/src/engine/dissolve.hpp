#pragma once

// The game's drawn fade of an entity (research story.md §13.23, "The drawn
// fade the game has", 2.51's exe and RTTI read offline): the entity event
// enteventsSetDissolveVisibility (parent redEvent, 0x48 bytes, no reflected
// field). The engine's own makers write three bytes after redEvent's 0x40:
// +0x40 visible, +0x41 the source (always 3), +0x42 the kind (0 a hide, 1 or
// 2 a show). No script can fill them, so the event is made here and queued
// by the script on the entity (Entity.QueueEvent).

#include <RED4ext/RED4ext.hpp>

#include <RedLib.hpp>

namespace tandem::plugin::engine {
// The startup check (engine/access.cpp): the class's size and parent as
// measured; the feature "dissolve" is on or off after it.
bool CheckDissolve();

// Game thread. A dissolve event, shown (kind 1) or hidden (kind 0); null
// when the feature is off.
Red::Handle<Red::IScriptable> DissolveEvent(bool visible);
} // namespace tandem::plugin::engine
