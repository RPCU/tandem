#pragma once
// The installed scripts' natives against the DLL's, at run time
// (degradations.md, "scripts natives"): `task natives:check` compares each
// *Natives.reds with its .cpp before a build leaves; this compares what is
// installed on the player's machine (compat::ScriptsFolder, a stale copy beside
// a new DLL) with what the DLL registered. Pure: the plugin reads the files
// and the RTTI, this parses and compares.

#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::natives {
// A native function: its parameters' types and its return type, as the
// script writes them (normalized: ref<X> and wref<X> are "ref", array<X>
// recursively, "Void" for none).
struct Signature {
  std::vector<std::string> params;
  std::string ret{"Void"};
  friend bool operator==(const Signature &, const Signature &) = default;
};

// Native classes' functions ("Class.Name") and native structs' fields (in
// order, "name:Type").
struct Contract {
  std::map<std::string, Signature> funcs;
  std::map<std::string, std::vector<std::string>> structs;
  void Merge(const Contract &other);
};

// The native declarations of one .reds file: `native class X` (its `native
// func`s), `native struct X` (its `native let`s). Comments are skipped.
Contract ParseReds(std::string_view text);

// A script type as compared: ref<X>/wref<X> "ref", array<X> recursively,
// spaces dropped.
std::string Normal(std::string_view reds);
// An RTTI type name as the script writes it ("array:Int32" array<Int32>,
// "handle:X"/"whandle:X" ref, "entEntityID" EntityID,
// "redResourceReferenceScriptToken" ResRef); "" for one this check does not
// know how to name (not compared: only the count is).
std::string RedsOfRtti(std::string_view rtti);

// What differs, one line each (empty: they match). `scripts` is what the
// installed files declare, `dll` what the DLL registered for the same
// classes and structs (a class or struct the scripts name and the DLL lacks
// is absent from `dll`). A type `dll` names "" is not compared.
std::vector<std::string> Compare(const Contract &scripts, const Contract &dll);
} // namespace tandem::natives
