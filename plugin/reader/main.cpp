// tandem_reader.dll (a test tool, never shipped): one native for
// tools/reader/TandemReader.reds to write a line to a log of its own
// (red4ext/logs/tandem_reader-*.log). It lets a test read what a save holds
// of our V in a game that has no tandem (tools/no-tandem-check.sh): the
// game's own LogChannel writes nothing without other mods. Nothing of
// tandem's is linked in.

#include <RED4ext/RED4ext.hpp>
#include <RedLib.hpp>

#include <cstdint>

namespace {
const RED4ext::v1::Logger *g_logger = nullptr;
RED4ext::v1::PluginHandle g_handle = nullptr;
} // namespace

namespace tandem::reader {
struct TandemReaderLog : Red::IScriptable {
  static void Write(Red::CString text) {
    if (g_logger)
      g_logger->Info(g_handle, text.c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemReaderLog);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::reader

RTTI_DEFINE_CLASS(tandem::reader::TandemReaderLog, "TandemReaderLog", { RTTI_METHOD(Write); });

RED4EXT_C_EXPORT bool RED4EXT_CALL Main(RED4ext::v1::PluginHandle handle,
                                        RED4ext::v1::EMainReason reason,
                                        const RED4ext::v1::Sdk *sdk) {
  if (reason == RED4ext::v1::EMainReason::Load) {
    g_handle = handle;
    g_logger = sdk->logger;
    Red::TypeInfoRegistrar::RegisterDiscovered();
  }
  return true;
}

RED4EXT_C_EXPORT void RED4EXT_CALL Query(RED4ext::v1::PluginInfo *info) {
  info->name = L"tandem_reader";
  info->author = L"tandem";
  info->version = RED4EXT_V1_SEMVER(0, 1, 0);
  info->runtime = RED4EXT_V1_RUNTIME_VERSION_INDEPENDENT;
  info->sdk = RED4EXT_V1_SDK_VERSION_CURRENT;
}

RED4EXT_C_EXPORT std::uint32_t RED4EXT_CALL Supports() { return RED4EXT_API_VERSION_1; }
