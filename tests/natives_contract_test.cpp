#include "tandem/natives_contract.hpp"

#include <doctest/doctest.h>

#include <filesystem>
#include <fstream>
#include <sstream>

using namespace tandem;

namespace {
constexpr std::string_view kReds = R"(// A comment: native func Nope() -> Bool
public native struct TandemThing {
  native let player: Uint32;
  native let names: array<String>; // trailing
}

public native class TandemSample extends IScriptable {
  public static native func IsOn() -> Bool
  public static native func Start(body: Int32)
  public static native func Take(who: ref<GameObject>, ids: array<TweakDBID>,
                                 at: Vector4) -> array<TandemThing>
  /* public static native func Hidden() */
  public static func Scripted() -> Bool { return true; }
}
)";
} // namespace

TEST_CASE("natives contract: the scripts' declarations are read as the script writes them") {
  const auto contract = natives::ParseReds(kReds);
  REQUIRE(contract.funcs.size() == 3);
  CHECK(contract.funcs.at("TandemSample.IsOn") == natives::Signature{{}, "Bool"});
  CHECK(contract.funcs.at("TandemSample.Start") == natives::Signature{{"Int32"}, "Void"});
  CHECK(contract.funcs.at("TandemSample.Take") ==
        natives::Signature{{"ref", "array<TweakDBID>", "Vector4"}, "array<TandemThing>"});
  CHECK_FALSE(contract.funcs.contains("TandemSample.Scripted"));
  CHECK_FALSE(contract.funcs.contains("TandemSample.Hidden"));
  CHECK(contract.structs.at("TandemThing") ==
        std::vector<std::string>{"player:Uint32", "names:array<String>"});
}

TEST_CASE("natives contract: RTTI names as the script writes them; unknown ones not compared") {
  CHECK(natives::RedsOfRtti("Int32") == "Int32");
  CHECK(natives::RedsOfRtti("array:Uint32") == "array<Uint32>");
  CHECK(natives::RedsOfRtti("handle:gameObject") == "ref");
  CHECK(natives::RedsOfRtti("whandle:gameObject") == "ref");
  CHECK(natives::RedsOfRtti("entEntityID") == "EntityID");
  CHECK(natives::RedsOfRtti("TandemThing") == "TandemThing");
  CHECK(natives::RedsOfRtti("array:TandemThing") == "array<TandemThing>");
  CHECK(natives::RedsOfRtti("gameSomethingNew").empty());
  CHECK(natives::RedsOfRtti("array:gameSomethingNew").empty());
}

TEST_CASE("natives contract: a stale script beside a new DLL is told, line by line") {
  const auto scripts = natives::ParseReds(kReds);
  auto dll = scripts;
  CHECK(natives::Compare(scripts, dll).empty());
  // A type the DLL's check cannot name is not compared, its count is.
  dll.funcs["TandemSample.Take"].params[0] = "";
  CHECK(natives::Compare(scripts, dll).empty());
  // A new native (the scripts do not know it), one gone, a type changed, a
  // struct's field added.
  dll.funcs["TandemSample.New"] = {};
  dll.funcs.erase("TandemSample.IsOn");
  dll.funcs["TandemSample.Start"].params[0] = "Float";
  dll.structs["TandemThing"].push_back("count:Int32");
  const auto lines = natives::Compare(scripts, dll);
  CHECK(lines == std::vector<std::string>{
                     "TandemSample.IsOn: in the scripts, not in the DLL",
                     "TandemSample.Start: the scripts (Int32) -> Void, the DLL (Float) -> Void",
                     "TandemSample.New: in the DLL, not in the scripts",
                     "struct TandemThing: its fields differ"});
}

TEST_CASE("natives contract: every *Natives.reds of the tree is read whole") {
  // The parser against the real files: as many native funcs as the
  // declarations natives:check reads (a `native func` per declaration).
  const std::filesystem::path dir = TANDEM_SOURCE_DIR "/scripts/tandem";
  std::size_t declared = 0, parsed = 0;
  for (const auto &entry : std::filesystem::directory_iterator(dir)) {
    const auto name = entry.path().filename().string();
    if (!name.ends_with("Natives.reds"))
      continue;
    std::ifstream file(entry.path());
    std::stringstream text;
    text << file.rdbuf();
    const auto source = text.str();
    parsed += natives::ParseReds(source).funcs.size();
    for (std::size_t at = source.find("native func"); at != std::string::npos;
         at = source.find("native func", at + 1)) {
      const auto line = source.rfind('\n', at);
      const auto start = line == std::string::npos ? 0 : line + 1;
      if (source.substr(start, at - start).find("//") == std::string::npos)
        ++declared;
    }
  }
  CHECK(declared > 1000);
  CHECK(parsed == declared);
}
