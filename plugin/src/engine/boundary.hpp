#pragma once
// The golden recorder's engine boundary (tandem.ini golden = on): see
// boundary.cpp and docs/architecture/recordings.md, "Golden traces".

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <filesystem>
#include <string>

namespace tandem::plugin::engine {
// At load, golden = on only: the script VM's call opcodes and its entry from
// native code are hooked, passive (one flag read, then the engine's own).
bool InstallBoundary(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle,
                     std::filesystem::path file);
// Game thread, once our scripts are registered (the first frames): the
// layout check on TandemGoldenProbe's bytecode (Golden.reds); recording
// starts only when it passes. False: off, the trace file and the log say why.
bool ArmBoundary();
bool BoundaryArmed();
// The trace's state: "off", "armed: N entries…", "stopped: why".
std::string BoundaryStatus();
// `golden cut`: this segment closed (its summary line), the next opened.
std::string CutBoundary();
void RemoveBoundary(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
} // namespace tandem::plugin::engine
