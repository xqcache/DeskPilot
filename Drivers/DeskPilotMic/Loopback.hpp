#pragma once

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <mutex>

namespace mic {
constexpr uint32_t period = 512, delay = 3072, capacity = 16384;
constexpr double rate = 48000;
static_assert(std::atomic<uint64_t>::is_always_lock_free);
static_assert(std::atomic<uint32_t>::is_always_lock_free);

// One mixed writer, multiple independent readers on the HAL sample timeline.
// Only StartIO/StopIO take the lifecycle lock. The audio thread never waits.
class Loopback {
  struct Frame {
    std::atomic<uint64_t> stamp{UINT64_MAX}, stereo{0};
  };
  Frame ring[capacity];
  std::mutex lifecycle;
  std::atomic<uint32_t> clients{0};
  std::atomic<uint64_t> origin{0};

public:
  std::atomic<uint32_t> active[2]{{1}, {1}};

  template <class Clock> void start(Clock now) {
    std::lock_guard<std::mutex> lock(lifecycle);
    if (!running()) {
      origin.store(now());
    }
    ++clients;
  }

  bool stop() {
    std::lock_guard<std::mutex> lock(lifecycle);
    if (!running())
      return false;
    if (--clients == 0) {
      for (auto &slot : ring) {
        slot.stamp.store(UINT64_MAX);
        slot.stereo.store(0);
      }
    }
    return true;
  }

  bool running() const { return clients.load() != 0; }

  template <class Clock>
  void timestamp(Clock now, double ticks, double &sample, uint64_t &host,
                 uint64_t &seed) const {
    // The same host tick identifies the timeline and anchors its timestamps.
    const auto start = origin.load();
    seed = start;
    const auto current = now();
    sample = start && current >= start
                 ? std::floor((current - start) / (ticks * period)) * period
                 : 0;
    host = start + uint64_t(sample * ticks);
  }

  // Reject malformed timestamps before conversion. Negative preroll is legal.
  bool transfer(bool write, double time, uint32_t count, void *data) {
    auto *bytes = static_cast<uint8_t *>(data);
    if (count > capacity)
      return false;
    const bool valid = std::isfinite(time) && std::abs(time) < 0x1p53;
    if (!valid || !running()) {
      if (!write)
        std::memset(bytes, 0, count * 8);
      return valid;
    }
    const auto first = static_cast<int64_t>(time) - (write ? 0 : delay);
    const bool enabled = active[write].load();
    for (uint32_t i = 0; i < count; ++i) {
      const auto sample = first + i;
      const auto t = static_cast<uint64_t>(sample);
      auto &slot = ring[t % capacity];
      uint64_t pair = 0;
      if (write) {
        if (sample < 0)
          continue;
        if (enabled)
          std::memcpy(&pair, bytes + 8 * i, 8);
        slot.stamp.store(UINT64_MAX);
        slot.stereo.store(pair);
        slot.stamp.store(t);
      } else {
        if (enabled && sample >= 0 && slot.stamp.load() == t) {
          pair = slot.stereo.load();
          if (slot.stamp.load() != t)
            pair = 0;
        }
        std::memcpy(bytes + 8 * i, &pair, 8);
      }
    }
    return true;
  }
};
} // namespace mic
