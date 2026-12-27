#include <RED4ext/RED4ext.hpp>

#include "scripts_check.hpp"

#include "degradations.hpp"
#include "log.hpp"
#include "tandem/compat.hpp"
#include "tandem/natives_contract.hpp"

#include <RedLib.hpp>

#include <format>
#include <fstream>
#include <set>
#include <sstream>
#include <string>

namespace tandem::plugin {
namespace {
std::string TypeOf(const Red::CProperty *property) {
  return property && property->type ? natives::RedsOfRtti(property->type->GetName().ToString())
                                    : std::string();
}

natives::Signature SignatureOf(const Red::CBaseFunction *function) {
  natives::Signature signature;
  for (const auto *param : function->params)
    signature.params.push_back(TypeOf(param));
  signature.ret = function->returnType && function->returnType->type ? TypeOf(function->returnType)
                                                                     : std::string("Void");
  return signature;
}
} // namespace

void CheckInstalledNatives(const std::filesystem::path &game) {
  const auto folder = compat::ScriptsFolder(game);
  natives::Contract scripts;
  std::error_code ec;
  std::size_t files = 0;
  for (std::filesystem::recursive_directory_iterator it(folder, ec), end; !ec && it != end;
       it.increment(ec)) {
    std::error_code ignored;
    if (!it->is_regular_file(ignored) || !it->path().filename().string().ends_with("Natives.reds"))
      continue;
    std::ifstream file(it->path(), std::ios::binary);
    std::stringstream text;
    text << file.rdbuf();
    scripts.Merge(natives::ParseReds(text.str()));
    ++files;
  }
  if (files == 0) {
    // No scripts at all is the startup check's (compat: tandem scripts missing).
    log::Info("scripts natives: no *Natives.reds under {}, not compared", log::Shown(folder));
    return;
  }
  // What this DLL registered for the classes and structs the scripts name.
  natives::Contract dll;
  auto *rtti = Red::CRTTISystem::Get();
  std::set<std::string> classes;
  for (const auto &[name, signature] : scripts.funcs)
    classes.insert(name.substr(0, name.find('.')));
  for (const auto &name : classes) {
    auto *type = rtti ? rtti->GetClass(Red::CName(name.c_str())) : nullptr;
    if (!type)
      continue; // each of its functions: "in the scripts, not in the DLL"
    // A native one, or one the scripts declare native (whatever flags the
    // registration set); a script's own function in the class is not ours.
    const auto take = [&](const Red::CBaseFunction *function) {
      if (!function)
        return;
      const auto key = name + "." + function->shortName.ToString();
      if (function->flags.isNative || scripts.funcs.contains(key))
        dll.funcs[key] = SignatureOf(function);
    };
    for (const auto *function : type->funcs)
      take(function);
    for (const auto *function : type->staticFuncs)
      take(function);
  }
  for (const auto &[name, fields] : scripts.structs) {
    auto *type = rtti ? rtti->GetClass(Red::CName(name.c_str())) : nullptr;
    if (!type)
      continue;
    auto &ours = dll.structs[name];
    for (const auto *property : type->props)
      if (property)
        ours.push_back(std::string(property->name.ToString()) + ":" + TypeOf(property));
  }
  const auto differences = natives::Compare(scripts, dll);
  if (differences.empty()) {
    log::Info("scripts natives: {} function(s), {} struct(s) in {} file(s) match this DLL",
              scripts.funcs.size(), scripts.structs.size(), files);
    return;
  }
  for (const auto &line : differences)
    log::Warn("scripts natives: {}", line);
  Degradations::Get().Start(
      "scripts natives",
      std::format("{} difference(s) between the installed scripts and this DLL, first: {}",
                  differences.size(), differences.front()));
}
} // namespace tandem::plugin
