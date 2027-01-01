#pragma once

#include <cstdint>

namespace nightfall {

// Notices when Android has stopped asking for sound. miniaudio reopens the
// output when it changes, but gives up after four failed tries and would stay
// silent until the stream is restarted.
class PlaybackWatchdog {
public:
    static constexpr int64_t STALL_MS = 1000;

    // Call regularly with the number of times Android has asked for sound.
    // True once per second for as long as it hasn't.
    bool stalled(uint64_t requests, int64_t now_ms) {
        if (!started_ || requests != requests_) {
            started_ = true;
            requests_ = requests;
            since_ms_ = now_ms;
            return false;
        }
        if (now_ms - since_ms_ < STALL_MS) return false;
        since_ms_ = now_ms;
        return true;
    }

    // Forget the past, so time spent paused doesn't count as a stall.
    void reset() { started_ = false; }

private:
    bool started_ = false;
    uint64_t requests_ = 0;
    int64_t since_ms_ = 0;
};

} // namespace nightfall
