#include "../addons/nightfall-stream/src/audio/playback_queue.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <random>

using nightfall::PlaybackQueue;

static void check(bool ok, const char *what) {
    if (ok) return;
    std::fprintf(stderr, "FAIL: %s\n", what);
    std::exit(1);
}

constexpr double PI = 3.14159265358979323846;

struct Sim {
    PlaybackQueue queue{48000, 2};
    size_t sent = 0, chunk;
    double jitter_ms, max_jump = 0, last = 0, delay_sum = 0;
    size_t delay_count = 0;
    bool swapped = false;
    std::mt19937 rng{7};
    double now = 0, next_send = 0, arrival = 0;

    Sim(size_t chunk, double jitter_ms) : chunk(chunk), jitter_ms(jitter_ms) {}

    // 5 ms packets, each up to jitter_ms late but in order. Left is a 440 Hz
    // tone; right is always the opposite, so a swap or a cut shows up.
    void run(double seconds, bool measure, size_t backlog = 0) {
        std::vector<float> packet(480), out(chunk * 2);
        auto send = [&] {
            for (size_t i = 0; i < 240; ++i, ++sent) {
                packet[i * 2] = 0.5f + 0.25f * (float)std::sin(2 * PI * 440 * sent / 48000.0);
                packet[i * 2 + 1] = -packet[i * 2];
            }
            queue.write(packet.data(), 240);
        };
        for (size_t i = 0; i < backlog; ++i) send();
        std::uniform_real_distribution<double> late(0, jitter_ms);
        for (double end = now + seconds * 1000; now < end; now += chunk / 48.0) {
            while (arrival <= now) {
                send();
                next_send += 5;
                arrival = std::max(arrival, next_send + late(rng));
            }
            queue.read(out.data(), chunk);
            for (size_t i = 0; i < chunk; ++i) {
                if (out[i * 2] < 0) swapped = true;
                if (measure) max_jump = std::max(max_jump, std::fabs(out[i * 2] - last));
                last = out[i * 2];
            }
            if (measure) { delay_sum += queue.available() / 48.0; ++delay_count; }
        }
    }
    double delay() const { return delay_sum / delay_count; }
};

int main() {
    // A steady network with 35 ms piled up: the pile goes, with no cut heard.
    for (size_t chunk : {192, 960}) {
        Sim steady(chunk, 1);
        steady.run(1, false);
        size_t before = steady.queue.shortages();
        steady.run(0.1, false, 6);
        steady.run(12, true);
        // 440 Hz at this level moves 0.0144 per sample; a cut would jump far more.
        check(steady.max_jump < 0.016, "the surplus goes without a click");
        steady.delay_sum = steady.delay_count = 0;
        steady.run(5, true);
        std::printf("steady, %zu at a time: %.1f ms waiting\n", chunk, steady.delay());
        check(steady.queue.shortages() == before, "removing the surplus never runs short");
        check(steady.delay() < 14, "a steady network settles low");
    }

    // A rough network: the reserve grows until it stops running short.
    for (size_t chunk : {64, 192, 240, 960}) {
        Sim rough(chunk, 15);
        rough.run(30, false);
        size_t early = rough.queue.shortages();
        rough.run(60, true);
        std::printf("rough, %zu at a time: %zu early shortages, %zu later, %.1f ms waiting\n", chunk, early,
            rough.queue.shortages() - early, rough.delay());
        check(rough.queue.shortages() - early <= 2, "a rough network settles");
        check(rough.delay() < 40, "the wait stays bounded");
        check(!rough.swapped, "left and right never swap");
    }

    // Playback stopped for a while: resume from the newest sound.
    PlaybackQueue paused(48000, 2);
    std::vector<float> data(480 * 2, 0.5f), out(192 * 2);
    for (int i = 0; i < 100; ++i) paused.write(data.data(), 480);
    paused.read(out.data(), 192);
    check(paused.available() <= 1920, "old sound is dropped after a pause");

    // Reads larger than the limit must still play.
    PlaybackQueue large(48000, 2);
    std::vector<float> big(4800 * 2);
    for (int i = 0; i < 5; ++i) large.write(data.data(), 480);
    large.read(big.data(), 4800);
    check(big[0] == 0.5f, "a very large read still plays");

    // The ring keeps whole frames when it wraps (it used to come up one short).
    nightfall::SpscRingBuffer<float> ring(8);
    float in[8] = {1, 2, 3, 4, 5, 6, 7, 8}, back[8] = {};
    ring.write(in, 6);
    ring.read(back, 6);
    ring.write(in, 6);
    check(ring.read_available() == 6 && ring.read(back, 8) == 6 && back[5] == 6, "wrapped reads are complete");
    std::puts("Playback queue tests passed");
}
