// Records as the rules read them (tandem/records.hpp;
// docs/architecture/mod-compat.md, "Record names"): `TandemRecords` static
// functions, declared on the script side in scripts/tandem/RecordNatives.reds:
// keep the two in sync (tools/check-natives.py reads every pair). Pure: they
// only convert and call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "tandem/records.hpp"

#include <RedLib.hpp>

#include <cstdint>
#include <string>
#include <vector>

namespace tandem::plugin {
namespace {
// A record's name (hash and length), as the script compares TweakDBIDs.
std::uint64_t Key(const Red::TweakDBID &id) {
  return static_cast<std::uint64_t>(id.name.hash) |
         (static_cast<std::uint64_t>(id.name.length) << 32);
}
} // namespace

struct TandemRecords : Red::IScriptable {
  // What a status effect or character record is to the rules
  // (records::KindsOf): a mask of records::Kind, from its id and its
  // gameplay tags.
  static std::int32_t Kinds(Red::TweakDBID id, Red::DynArray<Red::CName> tags) {
    std::vector<std::uint64_t> hashes;
    hashes.reserve(tags.size());
    for (const auto &tag : tags)
      hashes.push_back(tag.hash);
    return static_cast<std::int32_t>(records::KindsOf(Key(id), hashes));
  }

  // A record's name from our own table (records::NameOf), "" when not ours:
  // for the logs (TandemNames.Of).
  static Red::CString Name(Red::TweakDBID id) {
    return Red::CString(std::string(records::NameOf(Key(id))).c_str());
  }

  // Its id as text (records::HashOf), for one without a name.
  static Red::CString Hash(Red::TweakDBID id) {
    return Red::CString(records::HashOf(Key(id)).c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemRecords);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemRecords, "TandemRecords", {
  RTTI_METHOD(Kinds);
  RTTI_METHOD(Name);
  RTTI_METHOD(Hash);
});
