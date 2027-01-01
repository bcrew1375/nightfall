#pragma once

#include "spsc_ring.h"

#include <algorithm>
#include <cstddef>
#include <vector>

namespace nightfall {

// Received sound waiting to be played. Packets arrive unevenly, so some must
// wait, but every waiting millisecond is heard as delay behind the picture.
// Keeps a small reserve: grows it when the sound runs short, and plays a
// surplus off slightly fast (under 1%) instead of cutting it out.
//
// One thread writes and one thread reads. Counts are in frames.
class PlaybackQueue {
public:
    PlaybackQueue(int sample_rate, int channels)
        : ring_((size_t)sample_rate * channels / 5), channels_(channels), step_((size_t)sample_rate / 200),
          limit_(step_ * 8), window_((size_t)sample_rate * 2), reserve_(step_) {
        scratch_.resize((MAX_TRIM_CHUNK + MAX_TRIM_CHUNK / TRIM_EVERY) * channels_);
    }

    size_t available() const { return ring_.read_available() / channels_; }

    bool write(const float *data, size_t frames) {
        frames = std::min(frames, ring_.write_available() / channels_);
        return ring_.write(data, frames * channels_) == frames * channels_ && frames > 0;
    }

    // Always fills `out`, with silence where there is no sound.
    void read(float *out, size_t frames) {
        size_t waiting = available();
        // Sound that piled up while nothing played: only the newest is current.
        if (waiting > limit_ + frames) {
            ring_.discard((waiting - limit_) * channels_);
            waiting = limit_;
            _start_window();
        }
        if (!playing_) {
            // Collect the reserve first, or the next late packet cuts out again.
            if (waiting < std::min(frames + reserve_, limit_)) {
                std::fill(out, out + frames * channels_, 0.0f);
                return;
            }
            playing_ = true;
            _start_window();
        }
        if (waiting < frames) {
            ring_.read(out, waiting * channels_);
            std::fill(out + waiting * channels_, out + frames * channels_, 0.0f);
            playing_ = false;
            ++shortages_;
            reserve_ = std::min(reserve_ + step_, step_ * MAX_RESERVE_STEPS);
            return;
        }

        since_trim_ += frames;
        size_t extra = std::min({surplus_, std::max(frames / TRIM_EVERY, (size_t)1), waiting - frames});
        if (extra > 0 && since_trim_ >= TRIM_EVERY && frames >= 32 && frames <= MAX_TRIM_CHUNK) {
            _read_squeezed(out, frames, extra);
            waiting -= extra;
            surplus_ -= extra;
            since_trim_ = 0;
        } else {
            ring_.read(out, frames * channels_);
        }

        lowest_ = std::min(lowest_, waiting - frames);
        window_used_ += frames;
        if (window_used_ >= window_) {
            // What was never needed for two seconds is only delay.
            surplus_ = lowest_ > reserve_ ? lowest_ - reserve_ : 0;
            _start_window(surplus_);
        }
    }

    size_t reserve() const { return reserve_; }
    size_t shortages() const { return shortages_; }

private:
    static constexpr size_t TRIM_EVERY = 160; // One frame in this many: 0.6% fast at most.
    static constexpr size_t MAX_TRIM_CHUNK = 4096;
    static constexpr size_t MAX_RESERVE_STEPS = 4;

    void _start_window(size_t surplus = 0) {
        surplus_ = surplus;
        lowest_ = (size_t)-1;
        window_used_ = 0;
    }

    // Squeezes frames + extra into frames; continuous with the reads on each side.
    void _read_squeezed(float *out, size_t frames, size_t extra) {
        ring_.read(scratch_.data(), (frames + extra) * channels_);
        for (size_t i = 0; i < frames; ++i) {
            size_t from = i * (frames + extra) / frames;
            float t = (float)(i * (frames + extra) % frames) / (float)frames;
            for (size_t c = 0; c < channels_; ++c) {
                float a = scratch_[from * channels_ + c], b = scratch_[(from + 1) * channels_ + c];
                out[i * channels_ + c] = a + (b - a) * t;
            }
        }
    }

    SpscRingBuffer<float> ring_;
    const size_t channels_;
    const size_t step_;   // 5 ms
    const size_t limit_;  // 40 ms
    const size_t window_; // 2 s
    std::vector<float> scratch_;

    // Reader only.
    size_t reserve_;
    bool playing_ = false;
    size_t surplus_ = 0, since_trim_ = 0, lowest_ = (size_t)-1, window_used_ = 0, shortages_ = 0;
};

} // namespace nightfall
