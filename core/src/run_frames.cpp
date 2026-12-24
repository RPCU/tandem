#include "tandem/run_frames.hpp"

#include <charconv>
#include <cmath>
#include <format>
#include <utility>

namespace tandem::runs {
namespace {
constexpr std::string_view kVersionLine = "tandem-frames 1";

std::int64_t Tenths(float metres) {
  return std::isfinite(metres) ? std::llround(static_cast<double>(metres) * 1e4) : 0;
}
float Metres(std::int64_t tenths) { return static_cast<float>(static_cast<double>(tenths) / 1e4); }
// Seconds to microseconds and back, -1 for "not read".
std::int64_t StepUs(float seconds) {
  return std::isfinite(seconds) && seconds >= 0.f ? std::llround(static_cast<double>(seconds) * 1e6)
                                                  : -1;
}
float StepS(std::int64_t us) { return us < 0 ? -1.f : static_cast<float>(us) / 1e6f; }

// A line's numbers after its letter; false on anything else in it.
bool Numbers(std::string_view line, std::vector<std::int64_t> &into) {
  into.clear();
  while (!line.empty()) {
    if (line.front() == ' ') {
      line.remove_prefix(1);
      continue;
    }
    std::int64_t value = 0;
    const auto [end, error] = std::from_chars(line.data(), line.data() + line.size(), value);
    if (error != std::errc{} || (end != line.data() + line.size() && *end != ' '))
      return false;
    into.push_back(value);
    line.remove_prefix(static_cast<std::size_t>(end - line.data()));
  }
  return true;
}
} // namespace

void Writer::Number(std::int64_t value) {
  char digits[24];
  const auto end = std::to_chars(std::begin(digits), std::end(digits), value).ptr;
  m_text += ' ';
  m_text.append(digits, end);
}

void Writer::Move(Cell &last, const proto::Vec3 &to) {
  const Cell now{Tenths(to.x), Tenths(to.y), Tenths(to.z)};
  Number(now.x - last.x);
  Number(now.y - last.y);
  Number(now.z - last.z);
  last = now;
}

void Writer::Begin(std::uint64_t wallMs, std::uint64_t momentUs, std::string_view role) {
  m_text += std::format("{}\nT {} {} {}\n", kVersionLine, wallMs, momentUs, role);
}

void Writer::Add(const Frame &frame) {
  if (frame.number == m_frame && m_frame != 0)
    return;
  m_text += 'F';
  Number(static_cast<std::int64_t>(frame.number - m_frame));
  Number(static_cast<std::int64_t>(frame.momentUs - m_momentUs));
  // The host's clock less ours: small, or ours alone when there is none.
  Number(static_cast<std::int64_t>(frame.hostUs - frame.momentUs));
  Number(StepUs(frame.engineStepS));
  Number(StepUs(frame.worldStepS));
  Number(frame.dilation < 0.f || !std::isfinite(frame.dilation) ? -1 : Tenths(frame.dilation));
  m_text += '\n';
  m_frame = frame.number;
  m_momentUs = frame.momentUs;
}

void Writer::Add(const Car &car) {
  if (m_frame == 0)
    return; // in no frame we said
  auto &last = m_cars[car.player];
  m_text += 'C';
  Number(car.player);
  Number(static_cast<std::int64_t>(car.bodyDelayUs));
  Number(static_cast<std::int64_t>(car.delayUs));
  Move(last.at, car.at);
  for (const float part : {car.turn.i, car.turn.j, car.turn.k, car.turn.r})
    Number(Tenths(part));
  m_text += '\n';
}

void Writer::Add(const Body &body) {
  if (m_frame == 0)
    return;
  Placed(body.id, Holder::Stream);
  auto &last = m_bodies[body.id];
  if (last.frame == m_frame)
    return; // once a frame
  if (body.id >= m_slowFrom && last.frame != 0 && m_momentUs - last.momentUs < kSlowUs)
    return;
  last.frame = m_frame;
  last.momentUs = m_momentUs;
  m_text += 'B';
  Number(body.id);
  Number(body.placement);
  Move(last.at, body.wanted);
  Number(Tenths(body.at.x - body.wanted.x));
  Number(Tenths(body.at.y - body.wanted.y));
  Number(Tenths(body.at.z - body.wanted.z));
  m_text += '\n';
}

void Writer::Placed(std::uint32_t id, Holder holder) {
  auto &last = m_bodies[id];
  if (last.holder == holder || m_frame == 0)
    return;
  last.holder = holder;
  m_text += 'P';
  Number(id);
  Number(static_cast<std::int64_t>(holder));
  m_text += '\n';
}

std::string Writer::Take() { return std::exchange(m_text, {}); }

std::vector<Entry> Read(std::string_view text, std::string &error) {
  std::vector<Entry> entries;
  error.clear();
  struct Cell {
    std::int64_t at[3]{};
  };
  std::map<std::uint32_t, Cell> cars, bodies;
  Frame frame;
  std::vector<std::int64_t> n;
  std::size_t number = 0;
  while (!text.empty()) {
    const auto end = text.find('\n');
    ++number;
    const auto line = text.substr(0, end);
    const auto bad = [&] {
      error = std::format("line {}: {}", number, line.substr(0, 80));
      return entries;
    };
    if (end == std::string_view::npos)
      return bad(); // cut short
    text.remove_prefix(end + 1);
    if (number == 1) {
      if (line != kVersionLine)
        return bad();
      continue;
    }
    if (line.size() < 2)
      return bad();
    Entry entry;
    const auto rest = line.substr(1);
    if (line.front() == 'T') {
      const auto space = rest.rfind(' ');
      if (space == 0 || !Numbers(rest.substr(0, space), n) || n.size() != 2)
        return bad();
      entry.kind = Entry::Kind::Begin;
      entry.wallMs = static_cast<std::uint64_t>(n[0]);
      frame = {.momentUs = static_cast<std::uint64_t>(n[1])};
      entry.frame = frame;
      entry.role = rest.substr(space + 1);
      frame.momentUs = 0; // the first F's differences count from nothing
      entries.push_back(std::move(entry));
      continue;
    }
    if (!Numbers(rest, n))
      return bad();
    const auto place = [&n](Cell &cell, std::size_t from) {
      for (std::size_t axis = 0; axis < 3; ++axis)
        cell.at[axis] += n[from + axis];
      return proto::Vec3{Metres(cell.at[0]), Metres(cell.at[1]), Metres(cell.at[2])};
    };
    switch (line.front()) {
    case 'F':
      if (n.size() != 6)
        return bad();
      entry.kind = Entry::Kind::Frame;
      frame.number += static_cast<std::uint64_t>(n[0]);
      frame.momentUs += static_cast<std::uint64_t>(n[1]);
      frame.hostUs = frame.momentUs + static_cast<std::uint64_t>(n[2]);
      frame.engineStepS = StepS(n[3]);
      frame.worldStepS = StepS(n[4]);
      frame.dilation = n[5] < 0 ? -1.f : Metres(n[5]);
      break;
    case 'C':
      if (n.size() != 10)
        return bad();
      entry.kind = Entry::Kind::Car;
      entry.car = {.player = static_cast<proto::PlayerId>(n[0]),
                   .bodyDelayUs = static_cast<std::uint64_t>(n[1]),
                   .delayUs = static_cast<std::uint64_t>(n[2]),
                   .at = place(cars[static_cast<std::uint32_t>(n[0])], 3),
                   .turn = {Metres(n[6]), Metres(n[7]), Metres(n[8]), Metres(n[9])}};
      break;
    case 'B':
      if (n.size() != 8)
        return bad();
      entry.kind = Entry::Kind::Body;
      entry.body = {.id = static_cast<std::uint32_t>(n[0]),
                    .placement = static_cast<std::uint8_t>(n[1]),
                    .wanted = place(bodies[static_cast<std::uint32_t>(n[0])], 2),
                    .at = {}};
      entry.body.at = {entry.body.wanted.x + Metres(n[5]), entry.body.wanted.y + Metres(n[6]),
                       entry.body.wanted.z + Metres(n[7])};
      break;
    case 'P':
      if (n.size() != 2 || n[1] < 0 || n[1] > static_cast<std::int64_t>(Holder::Held))
        return bad();
      entry.kind = Entry::Kind::Placed;
      entry.body.id = static_cast<std::uint32_t>(n[0]);
      entry.holder = static_cast<Holder>(n[1]);
      break;
    default:
      return bad();
    }
    entry.frame = frame;
    entries.push_back(std::move(entry));
  }
  return entries;
}
} // namespace tandem::runs
