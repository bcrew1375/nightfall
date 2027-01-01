#pragma once

#include "platform_audio.h"
#include "playback_queue.h"
#ifdef __ANDROID__
#include "aaudio_buffer_policy.h"
#include "playback_watchdog.h"
#endif

struct ma_device;

namespace nightfall {

class MiniaudioBackend : public PlatformAudio {
public:
    MiniaudioBackend();
    ~MiniaudioBackend() override;

    bool initialize(int sample_rate, int channels, int buffer_frames) override;
    void shutdown() override;
    bool write_pcm(const float *data, size_t frames) override;
    void pause() override;
    void resume() override;
#ifdef __ANDROID__
    void set_app_paused(bool paused) override { app_paused_.store(paused); }
#endif
    int get_latency_ms() const override;
    std::string get_backend_name() const override;

private:
    static void _ma_data_callback(ma_device *pDevice, void *pOutput, const void *pInput, uint32_t frameCount);

#ifdef __ANDROID__
    void _limit_android_buffer(ma_device *device);
    // Only touched by the audio callback.
    void *tuned_stream_ = nullptr;
    int32_t tuned_size_ = 0;
    AAudioBufferPolicy buffer_policy_;

    void _reopen_if_stalled();
    std::atomic<uint64_t> requests_{0};
    std::atomic<bool> resumed_{false};
    std::atomic<bool> app_paused_{false};
    std::atomic<bool> reopened_while_paused_{false};
    PlaybackWatchdog watchdog_; // Only touched by the thread writing sound.
#endif

    ma_device *device_ = nullptr;
    PlaybackQueue *queue_ = nullptr;
    int sample_rate_ = 48000;
    int channels_ = 2;
    std::atomic<bool> paused_{false};
    std::atomic<bool> initialized_{false};
};

} // namespace nightfall
