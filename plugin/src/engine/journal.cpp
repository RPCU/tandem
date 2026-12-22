// One journal entry set alone (journal.hpp; research story.md §13.99,
// read on 2.50 and 2.51 offline with tools/re, read-only).
//
// gameJournalManager's ChangeEntryState (vtable +0x268, 0x1406c1a48 on
// 2.50) dispatches on the new state: Active climbs (each ancestor below the
// root folder, then the entry, through the setter), Succeeded and Failed
// end (the entry, then each Active child, down), anything else calls the
// setter (hash 633488107) once: (manager, &entry handle, state, notify, 1,
// 1). The setter reads the entry's state (vtable +0x2B0), changes nothing
// on the same state, refuses Failed on an Inactive entry, refuses an
// ancestor that is a quest description when its fifth argument is 2, writes
// the state, and calls the listeners when its sixth is 1. Called here as
// the Inactive path calls it, for any state. Its code is compared with what
// was measured: any difference turns the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "journal.hpp"

#include <RED4ext/Handle.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <cstdint>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kJournalSetAlone;

// Address-library hash (2.51; the same on 2.50).
constexpr std::uint32_t kSetOne = 633488107; // gameJournalManager's one-entry setter

using SetOne = std::uint8_t (*)(void *manager, RED4ext::Handle<RED4ext::IScriptable> *entry,
                                std::int32_t state, std::int32_t notify, std::int32_t asked,
                                std::int32_t listeners);

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};

// Measured on 2.51 (0x1427DB190).
constexpr Code kCode[] = {
    // call [rax+2B0h]: the entry's state.
    {kSetOne, 0x28, "ff90b0020000", "the entry's state read"},
    // cmp eax,r13d: the same state changes nothing.
    {kSetOne, 0x32, "413bc5", "the same state's test"},
    // cmp r13d,4 / cmp eax,1: Failed refused on an Inactive entry.
    {kSetOne, 0x3B, "4183fd04", "the Failed test"},
    {kSetOne, 0x41, "83f801", "the Inactive test"},
    // cmp dword [rbp+C0h],2: the fifth argument, 2 for an ancestor.
    {kSetOne, 0x6E, "83bdc000000002", "the ancestor's test"},
    // cmp dword [rbp+C8h],1: the sixth, 1 to call the listeners.
    {kSetOne, 0x515, "83bdc800000001", "the listeners' test"},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

SetOne Checked() {
  static const SetOne s_fn = []() -> SetOne {
    const auto base = CodeOf(FindAddress(kFeature, "the journal's one-entry setter", kSetOne));
    if (!base)
      return nullptr;
    for (const auto &code : kCode) {
      const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
      std::size_t i = 0;
      for (const char *p = code.bytes; *p; p += 2, ++i) {
        const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
        if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
          FeatureOff(kFeature, std::format("the journal's one-entry setter: {} differs from 2.51 "
                                           "at +0x{:X}",
                                           code.what, code.offset + i));
          return nullptr;
        }
      }
    }
    FeatureOn(kFeature);
    log::Info("journal set alone: on (2.51: the one-entry setter, no climb, no end)");
    return reinterpret_cast<SetOne>(base);
  }();
  return s_fn;
}
} // namespace

bool CheckJournal() { return Checked() != nullptr; }

int SetEntryAlone(RED4ext::IScriptable *manager, RED4ext::Handle<RED4ext::IScriptable> &entry,
                  std::int32_t state, std::int32_t notify, std::string &why) {
  const auto fn = Checked();
  if (!fn) {
    why = "the feature is off";
    return -1;
  }
  static auto *managerClass = RED4ext::CRTTISystem::Get()->GetClass("gameJournalManager");
  static auto *entryClass = RED4ext::CRTTISystem::Get()->GetClass("gameJournalEntry");
  if (!manager || !managerClass || !manager->GetType()->IsA(managerClass)) {
    why = "no journal manager";
    return -1;
  }
  if (!entry || !entryClass || !entry->GetType()->IsA(entryClass)) {
    why = "no journal entry";
    return -1;
  }
  if (state < 0 || state > 4) {
    why = std::format("no state {}", state);
    return -1;
  }
  return fn(manager, &entry, state, notify, 1, 1) != 0 ? 1 : 0;
}
} // namespace tandem::plugin::engine
