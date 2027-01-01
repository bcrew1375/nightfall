#pragma once

#include <algorithm>
#include <cstdint>

namespace nightfall {

// How full to keep Android's playback buffer. It opens with eight refills, all
// kept full and heard as delay: on Quest 3, 32 ms with its speakers and 160 ms
// with Bluetooth. Two small refills or one large one play without gaps; add one
// each time the sound actually runs short.
class AAudioBufferPolicy {
public:
    // The size to ask for on a newly opened stream; never more than it has.
    int32_t start(int32_t burst, int32_t current, int32_t capacity, int32_t sample_rate, int32_t underruns) {
        burst_ = std::max(burst, 1);
        capacity_ = capacity;
        underruns_ = underruns;
        // Bluetooth's 20 ms refills need no second one. Tiny ones still get 8 ms.
        int32_t refills = burst_ >= sample_rate / 100 ? 1 : 2;
        size_ = std::min(current, std::max(burst_ * refills, sample_rate / 125));
        return size_;
    }

    // The new size after an underrun, or 0 to leave it.
    int32_t update(int32_t underruns) {
        if (underruns <= underruns_) return 0;
        underruns_ = underruns;
        if (size_ >= capacity_) return 0;
        size_ = std::min(capacity_, size_ + burst_);
        return size_;
    }

private:
    int32_t burst_ = 1, capacity_ = 0, size_ = 0, underruns_ = 0;
};

} // namespace nightfall
