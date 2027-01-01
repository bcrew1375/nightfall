#include "../addons/nightfall-stream/src/audio/aaudio_buffer_policy.h"

#include <cstdio>
#include <cstdlib>

static void check(bool ok, const char *what) {
    if (ok) return;
    std::fprintf(stderr, "FAIL: %s\n", what);
    std::exit(1);
}

int main() {
    nightfall::AAudioBufferPolicy policy;
    // Quest 3 with Bluetooth, measured: 20 ms refills, a 160 ms buffer.
    check(policy.start(960, 7680, 7680, 48000, 3) == 960, "large refills start at one");
    check(policy.update(3) == 0, "underruns from before don't count");
    check(policy.update(4) == 1920, "an underrun adds one refill");
    check(policy.update(4) == 0, "the same underrun counts once");
    int underruns = 4;
    for (int i = 0; i < 20; ++i) policy.update(++underruns);
    check(policy.update(++underruns) == 0, "growth stops at what Android allocated");
    check(policy.start(960, 7680, 7680, 48000, 0) == 960, "a new stream starts over");
    check(policy.update(1) == 1920, "and counts its own underruns");

    // Quest 3, measured: 4 ms refills, a 32 ms buffer.
    check(policy.start(192, 1536, 1536, 48000, 0) == 384, "Quest 3 starts at 8 ms");
    check(policy.start(96, 3072, 3072, 48000, 0) == 384, "tiny refills still get 8 ms");
    check(policy.start(96, 192, 3072, 48000, 0) == 192, "an already small buffer isn't raised");
    check(policy.start(0, 4800, 4800, 48000, 0) == 384, "an unknown refill size is safe");
    std::puts("AAudio buffer policy tests passed");
}
