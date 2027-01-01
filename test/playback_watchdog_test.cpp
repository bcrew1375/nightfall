#include "../addons/nightfall-stream/src/audio/playback_watchdog.h"

#include <cstdio>
#include <cstdlib>

static void check(bool ok, const char *what) {
    if (ok) return;
    std::fprintf(stderr, "FAIL: %s\n", what);
    std::exit(1);
}

int main() {
    nightfall::PlaybackWatchdog watchdog;
    check(!watchdog.stalled(0, 50000), "the first check only starts the clock");
    check(!watchdog.stalled(0, 50999), "a short gap is normal when the output changes");
    check(watchdog.stalled(0, 51000), "a second of nothing is a stall");
    check(!watchdog.stalled(0, 51005), "asks once, not on every packet");
    check(watchdog.stalled(0, 52000), "and again a second later, for as long as it takes");
    check(!watchdog.stalled(1, 53500), "sound requested again means recovered");
    for (int i = 2; i < 500; ++i) check(!watchdog.stalled(i, 53500 + i * 20), "playing normally never stalls");
    watchdog.reset();
    check(!watchdog.stalled(499, 900000), "time spent paused doesn't count");
    check(watchdog.stalled(499, 901000), "but a stall after resuming does");
    std::puts("Playback watchdog tests passed");
}
