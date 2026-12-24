#pragma once

// The MSVC runtime's names of what this one has too (forced into every
// source of the bench).

#include <ctime>

inline int localtime_s(std::tm *out, const std::time_t *time) {
  return ::gmtime_r(time, out) ? 0 : 1; // (UTC: the same run on every machine)
}
inline int gmtime_s(std::tm *out, const std::time_t *time) { return ::gmtime_r(time, out) ? 0 : 1; }
