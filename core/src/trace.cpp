#include "tandem/trace.hpp"
#include "tandem/play.hpp"

#include <algorithm>
#include <array>
#include <cstdlib>
#include <cstring>
#include <format>
#include <map>
#include <utility>

namespace tandem::trace {
namespace {
// ---- a type's name, for the events (no reflection: the compiler's own) ----
template <class T> constexpr std::string_view RawName() {
#if defined(__clang__) || defined(__GNUC__)
  return __PRETTY_FUNCTION__;
#else
  return __FUNCSIG__;
#endif
}
template <class T> std::string_view ShortName() {
  std::string_view name = RawName<T>();
  if (const auto at = name.find("T = "); at != std::string_view::npos)
    name.remove_prefix(at + 4);
  if (const auto end = name.find_first_of(";]"); end != std::string_view::npos)
    name = name.substr(0, end);
  if (const auto colon = name.rfind("::"); colon != std::string_view::npos)
    name.remove_prefix(colon + 2);
  return name;
}
template <std::size_t... I> auto EventNames(std::index_sequence<I...>) {
  return std::array<std::string_view, sizeof...(I)>{
      ShortName<std::variant_alternative_t<I, SessionEventVariant>>()...};
}
const auto &Names() {
  static const auto names =
      EventNames(std::make_index_sequence<std::variant_size_v<SessionEventVariant>>());
  return names;
}

// ---- bytes ----
void Put8(std::vector<std::byte> &out, std::uint8_t v) { out.push_back(std::byte{v}); }
void PutLe(std::vector<std::byte> &out, std::uint64_t v, int bytes) {
  for (int i = 0; i < bytes; ++i)
    out.push_back(static_cast<std::byte>((v >> (8 * i)) & 0xFF));
}
void PutVar(std::vector<std::byte> &out, std::uint64_t v) {
  do {
    std::uint8_t b = v & 0x7F;
    v >>= 7;
    out.push_back(std::byte(b | (v ? 0x80 : 0)));
  } while (v);
}
void PutBytes(std::vector<std::byte> &out, std::span<const std::byte> bytes) {
  PutVar(out, bytes.size());
  out.insert(out.end(), bytes.begin(), bytes.end());
}
void PutStr(std::vector<std::byte> &out, std::string_view text) {
  PutBytes(out, std::as_bytes(std::span(text.data(), text.size())));
}

struct Reader {
  std::span<const std::byte> in;
  std::size_t at{};
  bool ok{true};
  bool More() const { return at < in.size(); }
  std::uint64_t Le(int bytes) {
    if (at + bytes > in.size()) {
      ok = false;
      return 0;
    }
    std::uint64_t v = 0;
    for (int i = 0; i < bytes; ++i)
      v |= std::uint64_t(std::to_integer<std::uint8_t>(in[at + i])) << (8 * i);
    at += bytes;
    return v;
  }
  std::uint64_t Var() {
    std::uint64_t v = 0;
    for (int shift = 0; shift < 64; shift += 7) {
      if (at >= in.size()) {
        ok = false;
        return 0;
      }
      const auto b = std::to_integer<std::uint8_t>(in[at++]);
      v |= std::uint64_t(b & 0x7F) << shift;
      if (!(b & 0x80))
        return v;
    }
    ok = false;
    return 0;
  }
  std::vector<std::byte> Bytes() {
    const auto n = Var();
    if (!ok || n > in.size() - at) {
      ok = false;
      return {};
    }
    std::vector<std::byte> out(in.begin() + at, in.begin() + at + n);
    at += n;
    return out;
  }
  std::string Str() {
    const auto bytes = Bytes();
    return {reinterpret_cast<const char *>(bytes.data()), bytes.size()};
  }
};

std::vector<std::byte> HeaderBytes(const Header &h) {
  std::vector<std::byte> out;
  PutLe(out, kMagic, 4);
  PutLe(out, h.version, 2);
  PutLe(out, h.protocol, 2);
  Put8(out, h.host);
  PutStr(out, h.name);
  Put8(out, static_cast<std::uint8_t>(h.body));
  Put8(out, (h.expansion ? 1 : 0) | (h.tellsMods ? 2 : 0) | (h.oldHelloLayout ? 4 : 0) |
                (h.settlesTrades ? 8 : 0));
  PutLe(out, h.speaks, 2);
  PutBytes(out, proto::Encode(proto::Message(h.install)));
  PutBytes(out, proto::Encode(
                    proto::Message(proto::ModList{.kind = proto::kModListed, .mods = h.mods})));
  for (const auto ms :
       {h.timeoutMs, h.takeoverMs, h.digestMs, h.resyncCooldownMs, h.skipAnswerMs, h.placeWaitMs})
    PutLe(out, ms, 4);
  if (h.version >= 2) { // (a trace of 1 written again keeps its layout)
    PutLe(out, h.graceMs, 4);
    PutLe(out, h.guests, 4);
  }
  PutLe(out, h.startUs, 8);
  PutStr(out, h.note);
  return out;
}

bool ReadHeader(Reader &r, Header &h, std::string &error) {
  if (r.Le(4) != kMagic) {
    error = "not a trace (no TTRC)";
    return false;
  }
  h.version = static_cast<std::uint16_t>(r.Le(2));
  if (h.version != kVersion && h.version != 1) {
    error = std::format("trace version {} (this build reads {})", h.version, kVersion);
    return false;
  }
  h.protocol = static_cast<std::uint16_t>(r.Le(2));
  h.host = r.Le(1) != 0;
  h.name = r.Str();
  h.body = static_cast<proto::Body>(r.Le(1));
  const auto flags = r.Le(1);
  h.expansion = flags & 1;
  h.tellsMods = flags & 2;
  h.oldHelloLayout = flags & 4;
  h.settlesTrades = flags & 8;
  h.speaks = static_cast<std::uint16_t>(r.Le(2));
  if (const auto install = proto::Decode(r.Bytes()))
    if (const auto *i = std::get_if<proto::Install>(&*install))
      h.install = *i;
  if (const auto mods = proto::Decode(r.Bytes()))
    if (const auto *m = std::get_if<proto::ModList>(&*mods))
      h.mods = m->mods;
  for (auto *ms : {&h.timeoutMs, &h.takeoverMs, &h.digestMs, &h.resyncCooldownMs, &h.skipAnswerMs,
                   &h.placeWaitMs})
    *ms = static_cast<std::uint32_t>(r.Le(4));
  // Version 1 has no grace time: its endpoint had none.
  h.graceMs = h.version >= 2 ? static_cast<std::uint32_t>(r.Le(4)) : 0;
  h.guests = h.version >= 2 ? static_cast<std::uint32_t>(r.Le(4)) : kMaxGuests;
  h.startUs = r.Le(8);
  h.note = r.Str();
  if (!r.ok)
    error = "the trace's header is cut short";
  return r.ok;
}

// An Update's clock readings, each as a step from the one before (the first
// from `base`).
void PutReadings(std::vector<std::byte> &out, const Entry &e) {
  PutVar(out, e.readings.size());
  auto last = e.readingsFromUs;
  for (const auto r : e.readings) {
    PutVar(out, r >= last ? r - last : 0);
    last = std::max(last, r);
  }
}

void EntryBytes(const Entry &e, std::uint64_t lastUs, std::vector<std::byte> &out) {
  Put8(out, static_cast<std::uint8_t>(e.kind));
  PutVar(out, e.atUs >= lastUs ? e.atUs - lastUs : 0);
  switch (e.kind) {
  case Kind::Update:
    PutVar(out, e.polledUs >= e.atUs ? e.polledUs - e.atUs : 0);
    break;
  case Kind::Idle:
    PutVar(out, e.polledUs >= e.atUs ? e.polledUs - e.atUs : 0);
    PutVar(out, e.timersUs >= e.polledUs ? e.timersUs - e.polledUs : 0);
    PutReadings(out, e);
    break;
  case Kind::Invoke:
    PutStr(out, e.text);
    PutVar(out, e.args.size());
    for (const auto &arg : e.args) {
      Put8(out, arg.kind);
      if (arg.kind == 0)
        PutVar(out, arg.number);
      else if (arg.kind == 1)
        PutBytes(out, arg.bytes);
      else {
        PutVar(out, arg.list.size());
        for (const auto v : arg.list)
          PutVar(out, v);
      }
    }
    break;
  case Kind::Net:
    Put8(out, static_cast<std::uint8_t>(e.net));
    PutVar(out, e.peer);
    PutBytes(out, e.bytes);
    PutStr(out, e.text);
    PutLe(out, e.helloVersion, 2);
    break;
  case Kind::Events:
    PutStr(out, e.text);
    PutVar(out, e.timersUs && e.timersUs <= e.atUs ? e.atUs - e.timersUs : 0);
    PutReadings(out, e);
    break;
  case Kind::Clock:
    PutReadings(out, e);
    break;
  case Kind::Leave:
    PutStr(out, e.text);
    break;
  case Kind::Call:
    PutBytes(out, e.bytes);
    break;
  case Kind::Out:
    PutVar(out, e.peer);
    PutBytes(out, e.bytes);
    break;
  }
}

std::string EventsText(const std::vector<SessionEvent> &events) {
  std::string text;
  for (const auto &event : events) {
    text += EventName(event.index());
    text += ',';
  }
  return text;
}

std::string NameOfBytes(std::span<const std::byte> bytes) {
  const auto message = proto::Decode(bytes);
  return message ? std::string(proto::NameOf(*message)) : std::string("(undecodable)");
}

// Two encodings of one message alike but for its clock readings: each byte
// that differs lies in an 8-byte little-endian number that, in both, reads as
// a time within a minute of one of `clocks` (the replay's own, the host's)
// and within `toleranceUs` of the other's (a stamp taken a few microseconds
// later in the replay than in the game).
bool AlikeBut(std::span<const std::byte> a, std::span<const std::byte> b, std::uint64_t toleranceUs,
              std::span<const std::uint64_t> clocks) {
  const auto nearClock = [&](std::uint64_t v) {
    for (const auto c : clocks)
      if (c && (v > c ? v - c : c - v) < 60'000'000)
        return true;
    return false;
  };
  if (a.size() != b.size())
    return false;
  const auto at = [](std::span<const std::byte> s, std::size_t i) {
    std::uint64_t v = 0;
    for (int k = 0; k < 8; ++k)
      v |= std::uint64_t(std::to_integer<std::uint8_t>(s[i + k])) << (8 * k);
    return v;
  };
  std::size_t i = 0;
  while (i < a.size()) {
    if (a[i] == b[i]) {
      ++i;
      continue;
    }
    bool covered = false;
    for (std::size_t back = 0; back < 8 && !covered; ++back) {
      if (i < back || i - back + 8 > a.size())
        continue;
      const auto j = i - back;
      const auto x = at(a, j), y = at(b, j);
      const auto gap = x > y ? x - y : y - x;
      if (gap <= toleranceUs && nearClock(x) && nearClock(y)) {
        covered = true;
        i = j + 8;
      }
    }
    if (!covered)
      return false;
  }
  return true;
}
// The same message but for its own clock readings, decoded: every timeUs
// within 2 ms of the other's (a pose frame's: its low 32 bits), a state's
// step back (100 us steps) within 2 ms too.
bool AlikeDecoded(std::span<const std::byte> a, std::span<const std::byte> b) {
  auto x = proto::Decode(a);
  const auto y = proto::Decode(b);
  if (!x || !y || x->index() != y->index())
    return false;
  bool near = true;
  std::visit(
      [&](auto &mx) {
        using M = std::decay_t<decltype(mx)>;
        const auto *my = std::get_if<M>(&*y);
        if (!my)
          return;
        if constexpr (requires { mx.timeUs; }) {
          const auto gap = static_cast<std::uint32_t>(mx.timeUs - my->timeUs);
          near = near && (gap <= 2'000 || gap >= 0xFFFF'FFFFu - 2'000);
          mx.timeUs = my->timeUs;
        }
        // A pose frame's codes come from the body through libm, whose last
        // bit differs from one CPU to another (glibc picks its FMA paths):
        // a quantization step either way on its hips, a few of its packed
        // rotation bytes off.
        if constexpr (std::is_same_v<M, proto::PoseFrame>) {
          for (std::size_t i = 0; i < mx.hips.size(); ++i) {
            near = near && std::abs(int(mx.hips[i]) - int(my->hips[i])) <= 2;
            mx.hips[i] = my->hips[i];
          }
          // A bone's code (sent whole, as a step, or not) on either side of
          // its threshold: a few bones, and their bytes with them.
          std::size_t codes = 0;
          for (std::size_t slot = 0; slot < 4 * mx.codes.size(); ++slot)
            codes += mx.Code(slot) != my->Code(slot);
          near = near && codes <= 4;
          mx.codes = my->codes;
          if (mx.rotations.size() == my->rotations.size()) {
            std::size_t off = 0;
            for (std::size_t i = 0; i < mx.rotations.size(); ++i)
              off += mx.rotations[i] != my->rotations[i];
            near = near && off <= std::max<std::size_t>(2, mx.rotations.size() / 20);
            mx.rotations = my->rotations;
          } else {
            // Codes across a packing boundary: a few bytes more or less
            // (sim-seed-12 recorded on a laptop, replayed in CI: 42 bytes
            // for 40 and for 38).
            const auto gap = mx.rotations.size() > my->rotations.size()
                                 ? mx.rotations.size() - my->rotations.size()
                                 : my->rotations.size() - mx.rotations.size();
            near = near && gap <= std::max<std::size_t>(4, my->rotations.size() / 8);
            mx.rotations = my->rotations;
          }
        }
        if constexpr (requires { mx.before.timeBack; }) {
          const int gap = int(mx.before.timeBack) - int(my->before.timeBack);
          near = near && gap >= -20 && gap <= 20;
          mx.before.timeBack = my->before.timeBack;
        }
      },
      *x);
  return near && proto::Encode(*x) == proto::Encode(*y);
}
} // namespace

std::string_view EventName(std::size_t index) {
  const auto &names = Names();
  return index < names.size() ? names[index] : std::string_view("?");
}

// ---- the header ----

Header Header::Of(const Endpoint &endpoint, std::string note) {
  const auto &id = endpoint.OwnIdentity();
  const auto &t = endpoint.Timings();
  Header h;
  h.host = endpoint.IsHost();
  h.name = id.name;
  h.body = id.body;
  h.expansion = id.expansion;
  h.tellsMods = id.tellsMods;
  h.oldHelloLayout = id.oldHelloLayout;
  h.settlesTrades = id.settlesTrades;
  h.speaks = id.protocol;
  h.install = id.install;
  h.mods = id.mods;
  const auto ms = [](std::chrono::milliseconds d) { return static_cast<std::uint32_t>(d.count()); };
  h.timeoutMs = ms(t.timeout);
  h.takeoverMs = ms(t.takeover);
  h.digestMs = ms(t.digest);
  h.resyncCooldownMs = ms(t.resyncCooldown);
  h.skipAnswerMs = ms(t.skipAnswer);
  h.placeWaitMs = ms(t.placeWait);
  h.graceMs = ms(t.grace);
  h.guests = static_cast<std::uint32_t>(t.guests);
  h.note = std::move(note);
  return h;
}

Identity Header::ToIdentity() const {
  Identity id;
  id.name = name;
  id.body = body;
  id.install = install;
  id.mods = mods;
  id.tellsMods = tellsMods;
  id.expansion = expansion;
  id.protocol = speaks;
  id.oldHelloLayout = oldHelloLayout;
  id.settlesTrades = settlesTrades;
  return id;
}

Timing Header::ToTiming() const {
  using std::chrono::milliseconds;
  return {.timeout = milliseconds{timeoutMs},
          .takeover = milliseconds{takeoverMs},
          .digest = milliseconds{digestMs},
          .resyncCooldown = milliseconds{resyncCooldownMs},
          .skipAnswer = milliseconds{skipAnswerMs},
          .placeWait = milliseconds{placeWaitMs},
          .grace = milliseconds{graceMs},
          .guests = guests};
}

std::optional<proto::Message> Entry::Decoded() const {
  if (bytes.empty())
    return std::nullopt;
  return proto::Decode(bytes);
}

// ---- the file ----

std::vector<std::byte> Encode(const Trace &trace) {
  auto out = HeaderBytes(trace.header);
  std::uint64_t last = trace.header.startUs;
  for (const auto &entry : trace.entries) {
    EntryBytes(entry, last, out);
    last = std::max(last, entry.atUs);
  }
  return out;
}

void ReadReadings(Reader &r, Entry &e) {
  auto n = r.Var();
  auto last = e.readingsFromUs;
  for (; n > 0 && r.ok && e.readings.size() < 1 << 20; --n) {
    last += r.Var();
    e.readings.push_back(last);
  }
}

std::optional<Trace> Decode(std::span<const std::byte> bytes, std::string &error) {
  Reader r{bytes};
  Trace trace;
  if (!ReadHeader(r, trace.header, error))
    return std::nullopt;
  std::uint64_t last = trace.header.startUs, updateUs = last;
  while (r.More()) {
    Entry e;
    const auto kind = r.Le(1);
    if (kind > static_cast<std::uint64_t>(Kind::Clock)) {
      trace.truncated = true;
      break;
    }
    e.kind = static_cast<Kind>(kind);
    e.atUs = last + r.Var();
    switch (e.kind) {
    case Kind::Update:
      e.polledUs = e.atUs + r.Var();
      break;
    case Kind::Idle:
      e.polledUs = e.atUs + r.Var();
      e.timersUs = e.polledUs + r.Var();
      e.readingsFromUs = e.atUs;
      ReadReadings(r, e);
      break;
    case Kind::Invoke: {
      e.text = r.Str();
      const auto n = r.Var();
      for (std::uint64_t i = 0; i < n && r.ok && i < 64; ++i) {
        Endpoint::Tracer::Arg arg;
        arg.kind = static_cast<std::uint8_t>(r.Le(1));
        if (arg.kind == 0)
          arg.number = r.Var();
        else if (arg.kind == 1)
          arg.bytes = r.Bytes();
        else
          for (auto k = r.Var(); k > 0 && r.ok && arg.list.size() < 4096; --k)
            arg.list.push_back(r.Var());
        e.args.push_back(std::move(arg));
      }
      break;
    }
    case Kind::Net:
      e.net = static_cast<net::Event::Kind>(r.Le(1));
      e.peer = static_cast<std::uint32_t>(r.Var());
      e.bytes = r.Bytes();
      e.text = r.Str();
      e.helloVersion = static_cast<std::uint16_t>(r.Le(2));
      break;
    case Kind::Events: {
      e.text = r.Str();
      const auto back = r.Var();
      e.timersUs = back ? e.atUs - back : 0;
      e.readingsFromUs = updateUs;
      ReadReadings(r, e);
      break;
    }
    case Kind::Clock:
      e.readingsFromUs = e.atUs;
      ReadReadings(r, e);
      break;
    case Kind::Leave:
      e.text = r.Str();
      break;
    case Kind::Call:
      e.bytes = r.Bytes();
      break;
    case Kind::Out:
      e.peer = static_cast<std::uint32_t>(r.Var());
      e.bytes = r.Bytes();
      break;
    }
    if (!r.ok) {
      trace.truncated = true;
      break;
    }
    if (e.kind == Kind::Update)
      updateUs = e.atUs;
    last = e.atUs;
    trace.entries.push_back(std::move(e));
  }
  return trace;
}

bool Save(const std::filesystem::path &path, const Trace &trace, std::string &error) {
  const auto bytes = Encode(trace);
  std::ofstream out(path, std::ios::binary | std::ios::trunc);
  out.write(reinterpret_cast<const char *>(bytes.data()),
            static_cast<std::streamsize>(bytes.size()));
  if (!out) {
    error = "could not write " + path.string();
    return false;
  }
  return true;
}

std::optional<Trace> Load(const std::filesystem::path &path, std::string &error) {
  std::ifstream in(path, std::ios::binary);
  if (!in) {
    error = "could not read " + path.string();
    return std::nullopt;
  }
  std::vector<char> raw((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
  return Decode(std::as_bytes(std::span(raw.data(), raw.size())), error);
}

// ---- the recorder ----

Recorder::Recorder(Endpoint &endpoint, Options options)
    : m_endpoint(&endpoint), m_options(std::move(options)) {
  m_header = Header::Of(endpoint, m_options.note);
  m_header.startUs = m_lastUs = m_lastFlushUs = net::PeekNowUs();
  const auto head = HeaderBytes(m_header);
  if (!m_options.path.empty()) {
    std::error_code ec;
    if (m_options.path.has_parent_path())
      std::filesystem::create_directories(m_options.path.parent_path(), ec);
    m_out.open(m_options.path, std::ios::binary | std::ios::trunc);
    if (!m_out) {
      m_failed = true;
      m_error = "could not write " + m_options.path.string();
      return;
    }
    m_out.write(reinterpret_cast<const char *>(head.data()),
                static_cast<std::streamsize>(head.size()));
  } else {
    m_memory = head;
  }
  m_bytes = head.size();
  endpoint.SetTracer(this);
}

Recorder::~Recorder() { Detach(); }

void Recorder::Detach() {
  if (!m_endpoint)
    return;
  FlushCallReadings();
  m_endpoint->SetTracer(nullptr);
  m_endpoint = nullptr;
  Flush();
  if (m_out.is_open())
    m_out.close();
}

void Recorder::Put(const Entry &entry, std::vector<std::byte> &into) {
  EntryBytes(entry, m_lastUs, into);
  m_lastUs = std::max(m_lastUs, entry.atUs);
  ++m_entries;
}

void Recorder::Commit(std::vector<std::byte> &bytes) {
  m_pending.insert(m_pending.end(), bytes.begin(), bytes.end());
  m_bytes += bytes.size();
  bytes.clear();
  if (m_bytes > m_options.maxBytes && !m_full) {
    m_full = true;
    m_error = std::format("trace over {} MB: stopped", m_options.maxBytes >> 20);
  }
}

void Recorder::Flush() {
  if (m_pending.empty())
    return;
  if (m_out.is_open()) {
    m_out.write(reinterpret_cast<const char *>(m_pending.data()),
                static_cast<std::streamsize>(m_pending.size()));
    m_out.flush();
    if (!m_out) {
      m_failed = true;
      m_error = "could not write " + m_options.path.string();
    }
  } else {
    m_memory.insert(m_memory.end(), m_pending.begin(), m_pending.end());
  }
  m_pending.clear();
}

// The readings since the last call of the game's, as a Clock entry right
// after it, then what it sent (a call inside another is the outer one's: the
// replay hands them out in order across both). The entry comes before the
// sends: written after them it started from the last send's time, later than
// the readings that led to it, and a call the machine held for over 2 ms
// replayed with other stamps than it had.
void Recorder::FlushCallReadings() {
  if (!m_callSink)
    return;
  m_callSink = false;
  net::SetThreadReadings(nullptr);
  auto outs = std::exchange(m_callOuts, {});
  if (m_failed || m_full)
    return;
  std::vector<std::byte> bytes;
  if (!m_callReadings.empty()) {
    const auto at = std::max(m_lastUs, m_callReadings.front());
    Put({.kind = Kind::Clock, .atUs = at, .readings = m_callReadings, .readingsFromUs = at}, bytes);
    m_callReadings.clear();
  }
  for (const auto &out : outs)
    Put(out, bytes);
  Commit(bytes);
}

void Recorder::UpdateBegin(std::uint64_t nowUs) {
  FlushCallReadings();
  if (m_failed || m_full)
    return;
  m_inUpdate = true;
  m_updateBusy = false;
  m_updateHead = false;
  m_updateTimersUs = 0;
  m_update.clear();
  m_readings.clear();
  net::SetThreadReadings(&m_readings);
  m_updateUs = m_lastUs;
  m_updateBeginUs = nowUs;
}

void Recorder::Head() {
  if (m_updateHead)
    return;
  m_updateHead = true;
  Put({.kind = Kind::Update, .atUs = m_updateBeginUs, .polledUs = m_updateBeginUs}, m_update);
}

void Recorder::Polled(std::uint64_t nowUs) {
  if (!m_inUpdate || m_updateHead)
    return;
  m_updateHead = true;
  m_updatePolledUs = nowUs;
  Put({.kind = Kind::Update, .atUs = m_updateBeginUs, .polledUs = nowUs}, m_update);
}

void Recorder::Timers(std::uint64_t nowUs) {
  if (m_inUpdate)
    m_updateTimersUs = nowUs;
}

void Recorder::Invoke(std::string_view method, std::vector<Endpoint::Tracer::Arg> args) {
  if (m_inUpdate || m_failed || m_full)
    return;
  FlushCallReadings();
  std::vector<std::byte> bytes;
  Put({.kind = Kind::Invoke,
       .atUs = net::PeekNowUs(),
       .text = std::string(method),
       .args = std::move(args)},
      bytes);
  Commit(bytes);
  m_callSink = true;
  net::SetThreadReadings(&m_callReadings);
}

namespace {
// As it goes into a trace: a Hello's seat token (whose place a return takes)
// is shortened, still the same for the same game.
std::vector<std::byte> Traced(const proto::Message &message) {
  const auto *hello = std::get_if<proto::Hello>(&message);
  if (!hello || hello->seat <= 0xFFFF)
    return proto::Encode(message);
  auto shortened = *hello;
  shortened.seat = 1 + hello->seat % 0xFFFF;
  return proto::Encode(shortened);
}
} // namespace

void Recorder::Net(const net::Event &event) {
  if (!m_inUpdate)
    return;
  Entry e{.kind = Kind::Net, .atUs = net::PeekNowUs(), .net = event.kind, .peer = event.peer};
  if (event.message)
    e.bytes = Traced(*event.message);
  e.text = event.reason;
  e.helloVersion = event.helloVersion.value_or(0);
  Head();
  Put(e, m_update);
  m_updateBusy = true;
}

void Recorder::UpdateEnd(const std::vector<SessionEvent> &events) {
  if (!m_inUpdate)
    return;
  m_inUpdate = false;
  net::SetThreadReadings(nullptr);
  if (!m_updateBusy && events.empty()) {
    // Nothing happened but its timers: one small entry.
    m_lastUs = m_updateUs;
    if (m_updateHead)
      m_entries -= 1;
    m_update.clear();
    const auto polled = m_updateHead ? m_updatePolledUs : m_updateBeginUs;
    Put({.kind = Kind::Idle,
         .atUs = m_updateBeginUs,
         .polledUs = polled,
         .timersUs = std::max(m_updateTimersUs, polled),
         .readings = m_readings,
         .readingsFromUs = m_updateBeginUs},
        m_update);
    Commit(m_update);
  } else {
    Head();
    Put({.kind = Kind::Events,
         .atUs = net::PeekNowUs(),
         .text = EventsText(events),
         .timersUs = m_updateTimersUs,
         .readings = m_readings,
         .readingsFromUs = m_updateBeginUs},
        m_update);
    Commit(m_update);
  }
  const auto now = net::PeekNowUs();
  if (now - m_lastFlushUs >= m_options.flushUs) {
    m_lastFlushUs = now;
    Flush();
  }
}

void Recorder::Call(const proto::Message &message) {
  // A call inside an Update is the endpoint's own doing: its replay does it.
  if (m_inUpdate || m_failed || m_full)
    return;
  FlushCallReadings();
  std::vector<std::byte> bytes;
  Put({.kind = Kind::Call, .atUs = net::PeekNowUs(), .bytes = proto::Encode(message)}, bytes);
  Commit(bytes);
  m_callSink = true;
  net::SetThreadReadings(&m_callReadings);
}

void Recorder::Out(proto::PlayerId to, const proto::Message &message) {
  if (m_failed || (m_full && !m_inUpdate))
    return;
  Entry e{.kind = Kind::Out, .atUs = net::PeekNowUs(), .peer = to, .bytes = Traced(message)};
  if (m_inUpdate) {
    Head();
    Put(e, m_update);
    m_updateBusy = true;
    return;
  }
  if (m_callSink) {
    m_callOuts.push_back(std::move(e)); // after the call's readings
    return;
  }
  std::vector<std::byte> bytes;
  Put(e, bytes);
  Commit(bytes);
}

void Recorder::Left(const std::string &reason) {
  if (m_failed || m_full)
    return;
  FlushCallReadings();
  std::vector<std::byte> bytes;
  Put({.kind = Kind::Leave, .atUs = net::PeekNowUs(), .text = reason}, bytes);
  Commit(bytes);
  Flush();
}

Trace Recorder::Snapshot() const {
  std::string error;
  if (auto *self = const_cast<Recorder *>(this); self->m_callSink) {
    // (a snapshot between a call and the next: what the call sent is in it)
    self->FlushCallReadings();
    self->m_callSink = true;
    net::SetThreadReadings(&self->m_callReadings);
  }
  if (m_options.path.empty()) {
    auto bytes = m_memory;
    bytes.insert(bytes.end(), m_pending.begin(), m_pending.end());
    if (auto trace = Decode(bytes, error))
      return std::move(*trace);
    return {};
  }
  const_cast<Recorder *>(this)->Flush();
  if (auto trace = Load(m_options.path, error))
    return std::move(*trace);
  return {};
}

// ---- the calls ----

bool ApplyCall(Endpoint &endpoint, const proto::Message &message, proto::PlayerId to) {
  bool known = true;
  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, proto::TrafficClaim>)
          endpoint.ClaimTraffic(m.id, m.seat);
        else if constexpr (std::is_same_v<M, proto::Breach>)
          endpoint.SendBreach(m);
        else if constexpr (std::is_same_v<M, proto::DeviceFire>)
          endpoint.SendDeviceFire(m);
        else if constexpr (std::is_same_v<M, proto::DeviceHack>)
          endpoint.SendDeviceHack(m);
        else if constexpr (std::is_same_v<M, proto::Fracture>)
          endpoint.SendFracture(m);
        else if constexpr (std::is_same_v<M, proto::LinkDecline>)
          endpoint.SendLinkDecline(m);
        else if constexpr (std::is_same_v<M, proto::Mark>)
          endpoint.SendMark(m);
        else if constexpr (std::is_same_v<M, proto::NpcActionReply>)
          endpoint.SendNpcActionReply(to, m);
        else if constexpr (std::is_same_v<M, proto::RegroupAnswer>)
          endpoint.SendRegroupAnswer(m);
        else if constexpr (std::is_same_v<M, proto::Tag>)
          endpoint.SendTag(m);
        else if constexpr (std::is_same_v<M, proto::TrafficHack>)
          endpoint.SendTrafficHack(m);
        else if constexpr (std::is_same_v<M, proto::TrafficHit>)
          endpoint.SendTrafficHit(m);
        else if constexpr (std::is_same_v<M, proto::TurretHands>)
          endpoint.SendTurretHands(m);
        else if constexpr (std::is_same_v<M, proto::Link>)
          endpoint.SetLocalLink(m);
        else if constexpr (std::is_same_v<M, proto::Waypoint>)
          endpoint.SetLocalWaypoint(m);
        else if constexpr (std::is_same_v<M, proto::WorldItemTaken>)
          endpoint.TakeWorldItem(m.id, m.stack);
        else if constexpr (std::is_same_v<M, proto::LootList>)
          endpoint.OfferLoot(m);
        else if constexpr (std::is_same_v<M, proto::LootTaken>)
          endpoint.TakeLoot(m);
        else if constexpr (std::is_same_v<M, proto::Substitutes>)
          endpoint.SendSubstitutes(m);
        else if constexpr (std::is_same_v<M, proto::DeviceUse>)
          endpoint.UseDevice(m);
        else if constexpr (std::is_same_v<M, proto::VehicleDamage>)
          endpoint.SetVehicleDamage(m);
        else if constexpr (std::is_same_v<M, proto::VehicleCombat>)
          endpoint.SetLocalVehicleCombat(m);
        else if constexpr (std::is_same_v<M, proto::VehicleHit>)
          endpoint.SendVehicleHit(m);
        else if constexpr (std::is_same_v<M, proto::VehicleExit>)
          endpoint.SendVehicleExit(m);
        else if constexpr (std::is_same_v<M, proto::VehicleBump>)
          endpoint.SendVehicleBump(m);
        else if constexpr (std::is_same_v<M, proto::SceneCamera>)
          endpoint.SendSceneCamera(m);
        else if constexpr (std::is_same_v<M, proto::OpticsView>)
          endpoint.SendOpticsView(m);
        else if constexpr (std::is_same_v<M, proto::PropStates>)
          endpoint.SendPropStates(m);
        else if constexpr (std::is_same_v<M, proto::PropRest>)
          endpoint.SendPropRest(m);
        else if constexpr (std::is_same_v<M, proto::PropPush>)
          endpoint.SendPropPush(m);
        else if constexpr (std::is_same_v<M, proto::PropRefused>)
          endpoint.SendPropRefused(m);
        else if constexpr (std::is_same_v<M, proto::NpcReaction>)
          endpoint.SendNpcReaction(m);
        else if constexpr (std::is_same_v<M, proto::NpcRam>)
          endpoint.SendNpcRam(m);
        else if constexpr (std::is_same_v<M, proto::MountedFire>)
          endpoint.SendMountedFire(m);
        else if constexpr (std::is_same_v<M, proto::HitTaken>)
          endpoint.SendLocalHitTaken(m);
        else if constexpr (std::is_same_v<M, proto::Cue>)
          endpoint.SendLocalCue(m);
        else if constexpr (std::is_same_v<M, proto::GunnerAim>)
          endpoint.SendGunnerAim(m);
        else if constexpr (std::is_same_v<M, proto::Chase>)
          endpoint.SendChase(m);
        else if constexpr (std::is_same_v<M, proto::ActorPose>)
          endpoint.SendActorPose(m);
        else if constexpr (std::is_same_v<M, proto::Presence>)
          endpoint.SetLocalPresence(m);
        else if constexpr (std::is_same_v<M, proto::HostCard>)
          endpoint.SetHostCard(m);
        else
          known = false;
      },
      message);
  if (known)
    return true;
  if (proto::IsTrade(message)) {
    endpoint.SendTrade(message);
    return true;
  }
  if (std::holds_alternative<proto::ListenScene>(message) ||
      std::holds_alternative<proto::ListenLine>(message)) {
    endpoint.SendListen(message);
    return true;
  }
  if (proto::IsStory(message)) {
    endpoint.SendStory(message, to);
    return true;
  }
  // The rest: play's (our V, the host's world, combat).
  const bool kept = play::Keeps(message) || proto::IsCombat(message);
  bool world = false;
  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        world = std::is_same_v<M, proto::World> || std::is_same_v<M, proto::NpcSpawn> ||
                std::is_same_v<M, proto::NpcStates> || std::is_same_v<M, proto::NpcGone> ||
                std::is_same_v<M, proto::NpcHealth> || std::is_same_v<M, proto::NpcAnims> ||
                std::is_same_v<M, proto::NpcShot> || std::is_same_v<M, proto::NpcVoice> ||
                std::is_same_v<M, proto::NpcHackState> || std::is_same_v<M, proto::NpcStatus> ||
                std::is_same_v<M, proto::NpcHold> || std::is_same_v<M, proto::NpcSeat> ||
                std::is_same_v<M, proto::NpcAwareness> || std::is_same_v<M, proto::PlayerHit> ||
                std::is_same_v<M, proto::PlayerHack> || std::is_same_v<M, proto::NpcCue> ||
                std::is_same_v<M, proto::NpcShotAt> || std::is_same_v<M, proto::Pause> ||
                std::is_same_v<M, proto::Regroup> || std::is_same_v<M, proto::WorldItem> ||
                std::is_same_v<M, proto::SharedItem> || std::is_same_v<M, proto::DeviceState> ||
                std::is_same_v<M, proto::TrafficSpawn> || std::is_same_v<M, proto::TrafficStates> ||
                std::is_same_v<M, proto::TrafficGone> || std::is_same_v<M, proto::TrafficStatus> ||
                std::is_same_v<M, proto::Crime>;
      },
      message);
  if (!kept && !world)
    return false;
  play::ApplyHost(endpoint, message, to);
  return true;
}

// ---- the replay ----

std::string Diff::Line() const {
  return std::format("{:.3f} s: {}", static_cast<double>(atUs) / 1e6, what);
}

std::string Report::Summary() const {
  return std::format("{} steps ({} updates, {} calls), {} sent as recorded {}, {} diff(s){}{}{}",
                     steps, updates, calls, replayedOut, recordedOut, diffCount,
                     unapplied ? std::format(", {} call(s) not replayable", unapplied) : "",
                     undecodable ? std::format(", {} message(s) undecodable", undecodable) : "",
                     clockOff ? std::format(", {} update(s) read the clock otherwise", clockOff)
                              : "");
}

// What the replayed endpoint does in a step, and the clock its handlers read.
class Replayer::Capture : public Endpoint::Tracer {
public:
  explicit Capture(Replayer &replayer) : m_replayer(replayer) {}
  void UpdateBegin(std::uint64_t) override {}
  // Without the Update's readings (a trace that has none): the clock at
  // each point as the recorder saw it.
  bool Exact() const { return m_replayer.m_readings && !m_replayer.m_readings->empty(); }
  void Polled(std::uint64_t) override {
    if (m_polledUs && !Exact())
      m_replayer.m_now = m_polledUs;
  }
  void Timers(std::uint64_t) override {
    if (m_timersUs && !Exact())
      m_replayer.m_now = m_timersUs;
  }
  void Net(const net::Event &) override {
    if (m_netAt < m_netTimes.size() && !Exact())
      m_replayer.m_now = m_netTimes[m_netAt];
    ++m_netAt;
  }
  void UpdateEnd(const std::vector<SessionEvent> &events) override {
    m_events = EventsText(events);
  }
  void Call(const proto::Message &message) override {
    m_calls.push_back(CallKey(proto::Encode(message)));
  }
  void Invoke(std::string_view method, std::vector<Arg> args) override {
    m_calls.push_back(InvokeKey(method, args));
  }
  void Out(proto::PlayerId to, const proto::Message &message) override {
    m_sent.emplace_back(to, proto::Encode(message));
    m_replayer.m_stepSent.emplace_back(to, message);
  }
  void Left(const std::string &) override {}

  void Begin(std::vector<std::uint64_t> netTimes, std::uint64_t polledUs,
             std::uint64_t timersUs = 0) {
    m_netTimes = std::move(netTimes);
    m_netAt = 0;
    m_polledUs = polledUs;
    m_timersUs = timersUs;
    m_sent.clear();
    m_events.clear();
    m_calls.clear();
  }
  static std::string CallKey(const std::vector<std::byte> &bytes) {
    return "C" + std::string(reinterpret_cast<const char *>(bytes.data()), bytes.size());
  }
  static std::string InvokeKey(std::string_view method, const std::vector<Arg> &args) {
    std::vector<std::byte> bytes;
    EntryBytes({.kind = Kind::Invoke, .text = std::string(method), .args = args}, 0, bytes);
    return "I" + std::string(reinterpret_cast<const char *>(bytes.data()), bytes.size());
  }
  std::vector<std::pair<proto::PlayerId, std::vector<std::byte>>> m_sent;
  std::string m_events;
  std::vector<std::string> m_calls; // the game's calls the step made (the first its own)

private:
  Replayer &m_replayer;
  std::vector<std::uint64_t> m_netTimes;
  std::size_t m_netAt{};
  std::uint64_t m_polledUs{}, m_timersUs{};
};

// The replay's clock: the Update's recorded readings in order, then the
// last; a step without them, its recorded time.
class Replayer::Clock : public net::ClockSource {
public:
  explicit Clock(Replayer &replayer) : m_replayer(replayer) {}
  std::uint64_t Now() override {
    auto &r = m_replayer;
    ++r.m_reads;
    if (r.m_readings && r.m_readAt < r.m_readings->size())
      r.m_now = (*r.m_readings)[r.m_readAt++];
    return r.m_now;
  }
  std::uint64_t Peek() override { return m_replayer.m_now; }

private:
  Replayer &m_replayer;
};

Replayer::Replayer(const Trace &trace, Options options)
    : m_trace(trace), m_options(options), m_now(trace.header.startUs),
      m_clock(std::make_unique<Clock>(*this)) {
  net::SetThreadClock(m_clock.get());
  m_capture = std::make_unique<Capture>(*this);
  auto identity = trace.header.ToIdentity();
  // (The header has no seat token: a guest's own Hello says it.)
  for (const auto &entry : trace.entries)
    if (entry.kind == Kind::Out)
      if (const auto message = entry.Decoded())
        if (const auto *hello = std::get_if<proto::Hello>(&*message)) {
          identity.seat = hello->seat;
          break;
        }
  m_endpoint = Endpoint::Offline(std::move(identity), trace.header.host, trace.header.ToTiming());
  m_endpoint->SetTracer(m_capture.get());
  net::SetThreadClock(nullptr);
}

Replayer::~Replayer() {
  if (m_endpoint)
    m_endpoint->SetTracer(nullptr);
}

bool Replayer::Done() const { return m_next >= m_trace.entries.size(); }

bool Replayer::Alike(std::span<const std::byte> recorded, std::span<const std::byte> sent) const {
  const std::uint64_t clocks[] = {m_now, m_endpoint->PeekHostNowUs()};
  return AlikeBut(recorded, sent, 2'000, clocks) || AlikeDecoded(recorded, sent);
}

std::optional<proto::Message> Replayer::RecordedFor(const proto::Message &sent) {
  if (m_stepOutAt >= m_stepRecorded.size())
    return std::nullopt;
  const auto &rec = *m_stepRecorded[m_stepOutAt++];
  if (!Alike(rec.bytes, proto::Encode(sent)))
    return std::nullopt;
  return rec.Decoded();
}

// An Update read the clock as often as the recording's did: each reading
// went to the read that made it (a trace without readings: nothing to say).
void Replayer::CountReads() {
  if (m_readings && !m_readings->empty() && m_reads != m_readings->size())
    ++m_report.clockOff;
}

void Replayer::AddDiff(std::string what) {
  ++m_report.diffCount;
  if (m_report.diffs.size() < m_options.maxDiffs)
    m_report.diffs.push_back({m_now - m_trace.header.startUs, std::move(what)});
}

void Replayer::Compare(const std::string &step, const std::vector<const Entry *> &recordedOut,
                       const std::string &recordedEvents) {
  const auto &sent = m_capture->m_sent;
  m_report.recordedOut += recordedOut.size();
  m_report.replayedOut += sent.size();
  // Call steps: the recorded sends after the call may hold a later call's
  // that the trace does not name (one with nothing to record): the replay's
  // must be their beginning.
  const bool call = step != "update";
  const auto who = [](proto::PlayerId to) {
    return to == proto::kNoPlayer ? std::string("everyone") : std::format("player {}", to);
  };
  std::size_t i = 0;
  for (; i < sent.size(); ++i) {
    if (i >= recordedOut.size()) {
      AddDiff(std::format("{}: sent {} to {}, not in the recording", step,
                          NameOfBytes(sent[i].second), who(sent[i].first)));
      continue;
    }
    const auto &rec = *recordedOut[i];
    if (rec.peer != sent[i].first || !Alike(rec.bytes, sent[i].second)) {
      // Where they part (the same kind: its first differing byte).
      std::string where;
      if (rec.bytes.size() == sent[i].second.size()) {
        std::size_t at = 0;
        while (at < rec.bytes.size() && rec.bytes[at] == sent[i].second[at])
          ++at;
        where = std::format(" (byte {} of {}: {:02x} for {:02x})", at, rec.bytes.size(),
                            std::to_integer<int>(sent[i].second[at]),
                            std::to_integer<int>(rec.bytes[at]));
      } else {
        where = std::format(" ({} bytes for {})", sent[i].second.size(), rec.bytes.size());
      }
      AddDiff(std::format("{}: sent {} to {} where the recording has {} to {}{}", step,
                          NameOfBytes(sent[i].second), who(sent[i].first), NameOfBytes(rec.bytes),
                          who(rec.peer), where));
    }
  }
  if (!call)
    for (; i < recordedOut.size(); ++i)
      AddDiff(std::format("{}: did not send {} to {} (recorded)", step,
                          NameOfBytes(recordedOut[i]->bytes), who(recordedOut[i]->peer)));
  if (!call && m_capture->m_events != recordedEvents)
    AddDiff(std::format("update: events [{}] where the recording has [{}]",
                        m_capture->m_events.empty() ? "" : m_capture->m_events, recordedEvents));
}

namespace {
bool Starts(Kind kind) {
  return kind == Kind::Update || kind == Kind::Idle || kind == Kind::Call || kind == Kind::Leave ||
         kind == Kind::Invoke;
}
} // namespace

bool Replayer::Step() {
  const auto &entries = m_trace.entries;
  // Sends before any step, or after an Update (a call that says nothing to
  // record): not replayed.
  while (m_next < entries.size() && !Starts(entries[m_next].kind))
    ++m_next;
  if (m_next >= entries.size())
    return false;
  net::SetThreadClock(m_clock.get());
  m_readings = nullptr;
  m_readAt = 0;
  m_stepHeard.clear();
  m_stepSent.clear();
  const auto &head = entries[m_next++];
  m_now = head.atUs;
  ++m_report.steps;
  if (head.kind == Kind::Idle) {
    m_capture->Begin({}, head.polledUs, head.timersUs);
    m_stepRecorded.clear();
    m_stepOutAt = 0;
    m_readings = &head.readings;
    m_reads = 0;
    m_endpoint->Update();
    CountReads();
    m_readings = nullptr;
    Compare("update", {}, {});
  } else if (head.kind == Kind::Update) {
    ++m_report.updates;
    std::vector<std::uint64_t> netTimes;
    std::vector<const Entry *> outs;
    std::string events;
    std::uint64_t timers = 0;
    const std::vector<std::uint64_t> *readings = nullptr;
    auto *session = m_endpoint->OfflineSession();
    for (; m_next < entries.size(); ++m_next) {
      const auto &e = entries[m_next];
      if (e.kind == Kind::Events) {
        events = e.text;
        timers = e.timersUs;
        readings = &e.readings;
        ++m_next;
        break;
      }
      if (e.kind == Kind::Out) {
        outs.push_back(&e);
      } else if (e.kind == Kind::Net) {
        net::Event event{.kind = e.net, .peer = e.peer};
        event.reason = e.text;
        if (e.helloVersion)
          event.helloVersion = e.helloVersion;
        if (!e.bytes.empty()) {
          event.message = proto::Decode(e.bytes);
          if (!event.message) {
            ++m_report.undecodable;
            event.kind = net::Event::Kind::Malformed;
          } else {
            m_stepHeard.push_back(*event.message);
          }
        }
        netTimes.push_back(e.atUs);
        session->Inject(std::move(event));
      } else {
        break; // (a step cut short)
      }
    }
    m_capture->Begin(std::move(netTimes), head.polledUs, timers);
    m_stepRecorded = outs;
    m_stepOutAt = 0;
    m_readings = readings;
    m_reads = 0;
    m_endpoint->Update();
    CountReads();
    m_readings = nullptr;
    Compare("update", outs, events);
  } else {
    m_capture->Begin({}, 0);
    // Its readings (before its sends; after them in an older trace) and what
    // it sent.
    std::vector<const Entry *> outs;
    const auto take = [&] {
      for (; m_next < entries.size() &&
             (entries[m_next].kind == Kind::Out || entries[m_next].kind == Kind::Clock);
           ++m_next)
        if (entries[m_next].kind == Kind::Out)
          outs.push_back(&entries[m_next]);
    };
    const auto after = m_next;
    take();
    m_stepRecorded = outs;
    m_stepOutAt = 0;
    // Its readings, and on (a call inside it): up to the next Update.
    m_callClock.clear();
    for (std::size_t j = after;
         j < entries.size() && entries[j].kind != Kind::Update && entries[j].kind != Kind::Idle;
         ++j)
      if (entries[j].kind == Kind::Clock)
        m_callClock.insert(m_callClock.end(), entries[j].readings.begin(),
                           entries[j].readings.end());
    m_readings = &m_callClock;
    m_readAt = 0;
    std::string step;
    bool applied = true;
    if (head.kind == Kind::Leave) {
      step = "leave";
      m_endpoint->Leave(head.text);
    } else {
      ++m_report.calls;
      if (head.kind == Kind::Invoke) {
        step = "call " + head.text;
        applied = ApplyInvoke(*m_endpoint, head.text, head.args);
      } else if (const auto message = head.Decoded()) {
        step = std::format("call {}", proto::NameOf(*message));
        applied =
            ApplyCall(*m_endpoint, *message, outs.empty() ? proto::kNoPlayer : outs.front()->peer);
      } else {
        ++m_report.undecodable;
        applied = false;
      }
      if (!applied)
        ++m_report.unapplied;
    }
    // The calls this one made of its own (a call of the game's inside
    // another): the replay made them again, so their recorded steps are
    // this one's.
    for (std::size_t k = applied && head.kind != Kind::Leave ? 1 : 0; k < m_capture->m_calls.size();
         ++k) {
      std::size_t at = m_next;
      while (at < entries.size() && entries[at].kind == Kind::Clock)
        ++at;
      if (at >= entries.size())
        break;
      const auto &next = entries[at];
      const auto key = next.kind == Kind::Call     ? Capture::CallKey(next.bytes)
                       : next.kind == Kind::Invoke ? Capture::InvokeKey(next.text, next.args)
                                                   : std::string();
      if (key != m_capture->m_calls[k])
        continue;
      m_next = at + 1;
      take();
    }
    m_readings = nullptr;
    if (applied)
      Compare(step, outs, {});
  }
  if (m_onStep)
    m_onStep();
  net::SetThreadClock(nullptr);
  return true;
}

bool ApplyInvoke(Endpoint &endpoint, std::string_view method,
                 const std::vector<Endpoint::Tracer::Arg> &args) {
  const auto n = [&](std::size_t i) { return i < args.size() ? args[i].number : 0; };
  const auto message = [&](std::size_t i) -> std::optional<proto::Message> {
    if (i >= args.size() || args[i].kind != 1)
      return std::nullopt;
    return proto::Decode(args[i].bytes);
  };
  if (method == "PinNpc")
    endpoint.PinNpc(static_cast<proto::NpcId>(n(0)));
  else if (method == "RefuseNpc")
    endpoint.RefuseNpc(static_cast<proto::NpcId>(n(0)));
  else if (method == "AdoptNpc")
    endpoint.AdoptNpc(static_cast<proto::NpcId>(n(0)), n(1) != 0);
  else if (method == "RepeatLocalVehicle")
    endpoint.RepeatLocalVehicle();
  else if (method == "BumpEpoch")
    endpoint.BumpEpoch(static_cast<std::uint8_t>(n(0)));
  else if (method == "AskResync")
    endpoint.AskResync(static_cast<std::uint8_t>(n(0)));
  else if (method == "OurWorldAnew")
    endpoint.OurWorldAnew();
  else if (method == "LootAbsent")
    endpoint.LootAbsent({.kind = static_cast<proto::LootKind>(n(0)), .id = n(1)});
  else if (method == "OurBagsAnew")
    endpoint.OurBagsAnew(n(0) != 0);
  else if (method == "SetRegionHold")
    endpoint.SetRegionHold(n(0) != 0);
  else if (method == "SetLevelGap")
    endpoint.SetLevelGap(static_cast<std::uint8_t>(n(0)));
  else if (method == "SetSceneBudget")
    endpoint.SetSceneBudget(static_cast<std::uint32_t>(n(0)));
  else if (method == "SetCompact")
    endpoint.SetCompact(n(0) != 0);
  else if (method == "SendRacerSpawn") {
    if (const auto m = message(0))
      if (const auto *spawn = std::get_if<proto::TrafficSpawn>(&*m))
        endpoint.SendTrafficSpawn(*spawn, true);
  } else if (method == "AnswerTraffic")
    endpoint.AnswerTraffic(static_cast<proto::TrafficId>(n(0)), n(1) != 0);
  else if (method == "AskModNames")
    endpoint.AskModNames(static_cast<proto::PlayerId>(n(0)));
  else if (method == "WithdrawTimeSkip")
    endpoint.WithdrawTimeSkip();
  else if (method == "AnswerTimeSkip")
    endpoint.AnswerTimeSkip(static_cast<proto::PlayerId>(n(0)), static_cast<std::uint32_t>(n(1)),
                            n(2) != 0, static_cast<std::uint8_t>(n(3)));
  else if (method == "AskTimeSkip")
    endpoint.AskTimeSkip(static_cast<proto::SkipReason>(n(0)),
                         static_cast<std::int32_t>(static_cast<std::uint32_t>(n(1))),
                         static_cast<std::int32_t>(static_cast<std::uint32_t>(n(2))));
  else if (method == "TellSilent")
    endpoint.TellSilent(static_cast<proto::PlayerId>(n(0)), n(1) != 0);
  else if (method == "SetLocalStatusVisuals")
    endpoint.SetLocalStatusVisuals(args.empty() ? std::vector<std::uint64_t>{} : args[0].list);
  else if (method == "KeepTrades")
    endpoint.KeepTrades(args.empty() ? std::vector<std::uint64_t>{} : args[0].list);
  else if (method == "AskGunner")
    endpoint.AskGunner(static_cast<proto::VehicleRef>(n(0)), n(1), n(2) != 0);
  else if (method == "FreeGunner")
    endpoint.FreeGunner(static_cast<proto::VehicleRef>(n(0)));
  else if (method == "SendRigPose" || method == "SendRigTracks") {
    if (args.size() < 5)
      return false;
    const auto npc = static_cast<proto::NpcId>(n(0));
    const auto part = static_cast<std::uint8_t>(n(1));
    const auto rig = static_cast<std::uint32_t>(n(2));
    if (method == "SendRigPose") {
      const auto reference = Endpoint::TracedBones(args[3]);
      const auto pose = Endpoint::TracedBones(args[4]);
      endpoint.SendRigPose(npc, part, rig, reference, pose);
    } else {
      const auto reference = Endpoint::TracedFloats(args[3]);
      const auto values = Endpoint::TracedFloats(args[4]);
      endpoint.SendRigTracks(npc, part, rig, reference, values);
    }
  } else if (method == "AskDevice" || method == "GiveNpc" || method == "GiveTraffic") {
    const auto m = message(0);
    if (!m)
      return false;
    if (const auto *state = std::get_if<proto::DeviceState>(&*m); state && method == "AskDevice")
      endpoint.AskDevice(*state);
    else if (const auto *npc = std::get_if<proto::NpcHandoverState>(&*m))
      endpoint.GiveNpc(*npc);
    else if (const auto *car = std::get_if<proto::TrafficHandoverState>(&*m))
      endpoint.GiveTraffic(*car);
    else
      return false;
  } else
    return false;
  return true;
}

// ---- scrubbing ----

namespace {
template <class F> void EachName(proto::Message &message, F &&rename) {
  if (auto *hello = std::get_if<proto::Hello>(&message))
    rename(hello->name);
  else if (auto *roster = std::get_if<proto::Roster>(&message))
    for (auto &player : roster->players)
      rename(player.name);
  else if (auto *mods = std::get_if<proto::ModList>(&message))
    for (auto &mod : mods->mods)
      if (!mod.name.empty())
        mod.name = std::format("mod-{:016x}", mod.hash);
}
} // namespace

void Scrub(std::vector<Trace> &traces, const ScrubOptions &options) {
  std::map<std::string, std::string> names;
  const auto rename = [&](std::string &name) {
    if (name.empty())
      return;
    // "V (2)": the session's suffix kept.
    std::string base = name, suffix;
    if (const auto at = name.rfind(" ("); at != std::string::npos && name.back() == ')') {
      base = name.substr(0, at);
      suffix = name.substr(at);
    }
    auto [it, fresh] = names.try_emplace(base, "");
    if (fresh)
      it->second = std::format("Player {}", names.size());
    name = it->second + suffix;
  };
  for (auto &trace : traces) {
    rename(trace.header.name);
    for (auto &mod : trace.header.mods)
      if (!mod.name.empty())
        mod.name = std::format("mod-{:016x}", mod.hash);
    if (const auto space = trace.header.note.find(' '); space != std::string::npos)
      trace.header.note.resize(space);
    if (options.keepUs) {
      // Whole steps only: cut before the first step that begins too late.
      std::size_t keep = trace.entries.size();
      for (std::size_t i = 0; i < trace.entries.size(); ++i) {
        const auto &e = trace.entries[i];
        if ((e.kind == Kind::Update || e.kind == Kind::Call || e.kind == Kind::Leave) &&
            e.atUs - trace.header.startUs > options.keepUs) {
          keep = i;
          break;
        }
      }
      trace.entries.resize(keep);
    }
    for (auto &entry : trace.entries) {
      if (entry.bytes.empty())
        continue;
      auto message = proto::Decode(entry.bytes);
      if (!message)
        continue;
      const auto before = entry.bytes;
      EachName(*message, rename);
      auto after = proto::Encode(*message);
      if (after != before)
        entry.bytes = std::move(after);
    }
  }
  // The host's digests hash the players' names: each one the renamed host
  // computes again, where the host sent it and where a guest heard it.
  for (auto &host : traces) {
    if (!host.header.host)
      continue;
    std::map<std::pair<std::uint32_t, proto::PlayerId>, std::vector<std::byte>> digests;
    {
      Replayer replay(host);
      replay.OnStep([&] {
        for (const auto &[to, message] : replay.StepSent())
          if (const auto *digest = std::get_if<proto::Digest>(&message))
            digests[{digest->seq, to}] = proto::Encode(message);
      });
      replay.Run();
    }
    const auto patch = [&](Entry &entry, proto::PlayerId to) {
      const auto message = entry.Decoded();
      const auto *digest = message ? std::get_if<proto::Digest>(&*message) : nullptr;
      if (!digest)
        return;
      if (const auto it = digests.find({digest->seq, to}); it != digests.end())
        entry.bytes = it->second;
    };
    for (auto &entry : host.entries)
      if (entry.kind == Kind::Out)
        patch(entry, entry.peer);
    for (auto &guest : traces) {
      if (guest.header.host)
        continue;
      proto::PlayerId you = proto::kNoPlayer;
      for (auto &entry : guest.entries) {
        if (entry.kind != Kind::Net)
          continue;
        if (you == proto::kNoPlayer)
          if (const auto message = entry.Decoded())
            if (const auto *welcome = std::get_if<proto::Welcome>(&*message))
              you = welcome->you;
        if (you != proto::kNoPlayer)
          patch(entry, you);
      }
    }
  }
}
} // namespace tandem::trace
