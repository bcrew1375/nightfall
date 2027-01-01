#include "miniaudio_backend.h"

#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wall"
#pragma GCC diagnostic ignored "-Wextra"
#define MINIAUDIO_IMPLEMENTATION
#include <miniaudio.h>
#pragma GCC diagnostic pop

#include "nf_log.h"
#ifdef __ANDROID__
#include <aaudio/AAudio.h>
#include <pthread.h>

#include <chrono>
#endif

namespace nightfall {

MiniaudioBackend::MiniaudioBackend() {}

MiniaudioBackend::~MiniaudioBackend() {
    shutdown();
}

void MiniaudioBackend::_ma_data_callback(ma_device *pDevice, void *pOutput, const void * /*pInput*/, uint32_t frameCount) {
    auto *self = static_cast<MiniaudioBackend *>(pDevice->pUserData);
#ifdef __ANDROID__
    if (self) self->requests_.fetch_add(1, std::memory_order_relaxed);
#endif
    if (!self || !self->queue_ || self->paused_.load(std::memory_order_relaxed)) {
        memset(pOutput, 0, frameCount * 2 * sizeof(float));
        return;
    }

#ifdef __ANDROID__
    self->_limit_android_buffer(pDevice);
#endif

    size_t reserve = self->queue_->reserve();
    self->queue_->read(static_cast<float *>(pOutput), frameCount);
    if (self->queue_->reserve() != reserve) {
        NF_LOG("MiniaudioBackend", "Sound ran short; keeping %d ms in reserve", (int)(self->queue_->reserve() * 1000 / self->sample_rate_));
    }
}

#ifdef __ANDROID__
// Runs in the callback because miniaudio opens a new stream by itself when the
// output changes (earbuds connect), with the buffer back at Android's size.
void MiniaudioBackend::_limit_android_buffer(ma_device *device) {
    if (device->pContext->backend != ma_backend_aaudio) return;
    auto *stream = static_cast<AAudioStream *>(device->aaudio.pStreamPlayback);
    if (!stream) return;

    int32_t size = 0;
    // A new stream can reuse the old one's address, but not its smaller size.
    if (stream != tuned_stream_ || AAudioStream_getBufferSizeInFrames(stream) > tuned_size_) {
        tuned_stream_ = stream;
        size = buffer_policy_.start(AAudioStream_getFramesPerBurst(stream), AAudioStream_getBufferSizeInFrames(stream),
            AAudioStream_getBufferCapacityInFrames(stream), AAudioStream_getSampleRate(stream), AAudioStream_getXRunCount(stream));
    } else {
        size = buffer_policy_.update(AAudioStream_getXRunCount(stream));
    }
    if (size <= 0) return;
    int32_t actual = AAudioStream_setBufferSizeInFrames(stream, size);
    tuned_size_ = AAudioStream_getBufferSizeInFrames(stream); // Unchanged if refused.
    NF_LOG("MiniaudioBackend", "Android buffer: asked %d, got %d of %d frames, refill=%d, underruns=%d", size, actual,
        AAudioStream_getBufferCapacityInFrames(stream), AAudioStream_getFramesPerBurst(stream), AAudioStream_getXRunCount(stream));
}

void MiniaudioBackend::_reopen_if_stalled() {
    // A sleeping headset plays nothing, which is no reason to reopen. Horizon OS
    // even mutes an app that opens an output then, until it opens another awake.
    if (app_paused_.load()) {
        watchdog_.reset();
        return;
    }
    if (resumed_.exchange(false)) watchdog_.reset();
    if (!device_ || paused_.load() || device_->pContext->backend != ma_backend_aaudio) return;
    auto now = std::chrono::steady_clock::now().time_since_epoch();
    bool stalled = watchdog_.stalled(requests_.load(std::memory_order_relaxed), std::chrono::duration_cast<std::chrono::milliseconds>(now).count());
    bool muted = reopened_while_paused_.load();
    if (!stalled && !muted) return;

    // miniaudio holds this while it reopens the output. Let it finish.
    auto *lock = reinterpret_cast<pthread_mutex_t *>(&device_->aaudio.rerouteLock);
    if (pthread_mutex_trylock(lock) != 0) return;
    pthread_mutex_unlock(lock);

    reopened_while_paused_.store(false);
    NF_LOG("MiniaudioBackend", "%s; reopening it", muted ? "Sound output changed while paused" : "Sound output stopped");
    // Resuming with no working output leaves the device stopped, and then
    // reopening wouldn't start it.
    if (ma_device_get_state(device_) == ma_device_state_stopped && ma_device_start(device_) == MA_SUCCESS) return;
    ma_job job = ma_job_init(MA_JOB_TYPE_DEVICE_AAUDIO_REROUTE);
    job.data.device.aaudio.reroute.pDevice = device_;
    job.data.device.aaudio.reroute.deviceType = ma_device_type_playback;
    ma_device_job_thread_post(&device_->pContext->aaudio.jobThread, &job);
}
#endif

bool MiniaudioBackend::initialize(int sample_rate, int channels, int buffer_frames) {
    if (initialized_.load()) return true;

    sample_rate_ = sample_rate;
    channels_ = channels;

    queue_ = new PlaybackQueue(sample_rate, channels);

    device_ = new ma_device();
    ma_device_config config = ma_device_config_init(ma_device_type_playback);
    config.playback.format = ma_format_f32;
    config.playback.channels = (ma_uint32)channels;
    config.sampleRate = (ma_uint32)sample_rate;
    config.periodSizeInFrames = (ma_uint32)buffer_frames;
    config.dataCallback = _ma_data_callback;
    config.pUserData = this;
#ifdef __ANDROID__
    config.notificationCallback = [](const ma_device_notification *notification) {
        auto *self = static_cast<MiniaudioBackend *>(notification->pDevice->pUserData);
        if (notification->type == ma_device_notification_type_rerouted && self->app_paused_.load()) self->reopened_while_paused_.store(true);
    };
#endif

    ma_result result = ma_device_init(nullptr, &config, device_);
    if (result != MA_SUCCESS) {
        NF_LOG("MiniaudioBackend", "Init failed: %d", result);
        delete device_;
        device_ = nullptr;
        delete queue_;
        queue_ = nullptr;
        return false;
    }

    result = ma_device_start(device_);
    if (result != MA_SUCCESS) {
        NF_LOG("MiniaudioBackend", "Start failed: %d", result);
        ma_device_uninit(device_);
        delete device_;
        device_ = nullptr;
        delete queue_;
        queue_ = nullptr;
        return false;
    }

    initialized_.store(true);
    NF_LOG("MiniaudioBackend", "Initialized: %dHz %dch, period=%d, backend=%s",
           sample_rate, channels, buffer_frames, ma_get_backend_name(device_->pContext->backend));
    return true;
}

void MiniaudioBackend::shutdown() {
    if (!initialized_.load()) return;

    initialized_.store(false);

    if (device_) {
        ma_device_stop(device_);
        ma_device_uninit(device_);
        delete device_;
        device_ = nullptr;
    }

    if (queue_) {
        delete queue_;
        queue_ = nullptr;
    }
}

bool MiniaudioBackend::write_pcm(const float *data, size_t frames) {
    if (!queue_ || !initialized_.load()) return false;

#ifdef __ANDROID__
    _reopen_if_stalled();
#endif
    return queue_->write(data, frames);
}

void MiniaudioBackend::pause() {
    paused_.store(true);
    if (device_) ma_device_stop(device_);
}

void MiniaudioBackend::resume() {
#ifdef __ANDROID__
    resumed_.store(true);
#endif
    paused_.store(false);
    if (device_) ma_device_start(device_);
}

int MiniaudioBackend::get_latency_ms() const {
    if (!queue_ || !initialized_.load()) return 0;
    int frames = (int)queue_->available();
    if (sample_rate_ > 0) {
        return frames * 1000 / sample_rate_;
    }
    return 0;
}

std::string MiniaudioBackend::get_backend_name() const {
    if (device_ && device_->pContext) {
        return ma_get_backend_name(device_->pContext->backend);
    }
    return "miniaudio";
}

} // namespace nightfall
