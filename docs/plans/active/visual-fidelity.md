# Visual fidelity checklist

Updated 2027-01-01. **Focus: 2D desktop, 2D games and VR games. AI 3D is
parked.** Native output already matches the decoded frame on the Quest: borders,
crops, side-by-side eyes and neutral greys. What limits quality now is what the
host sends and how the headset scales it. **Next: bitrate for a 1440p
desktop.** Desktop XR still lacks the Meteor runtime.

Work through the priorities below first, then P0 to P3. Check an item only for
the renderer tested. Record the date, build, fixture and result below. For
investigations, a measured result showing no change is needed also counts as
completion.

## Current priorities

- [x] Quest compositor supersampling on the native desktop screens: tried and removed on 2026-12-27. Off, normal and quality looked the same to the user at 1440p. Compositor GPU time (VrApi `TW`, 1440p72, about 32 one-second samples each, headset worn): 1.76, 1.79 and 1.89 ms. Meta calls these filters suggestions the compositor may ignore. PCVR keeps its own option.
- [ ] **Desktop:** wavy text at 1440p with the head still. Cause: the headset shrinks the picture. The screen's pose did not move over 12 s and no frames were stale; a 2.24 m screen at 1.97 m has about 40 stream pixels per degree against the panel's roughly 25; and the waves all but vanish with the screen close. The native SDR and HDR shaders now average what lands on one panel pixel (`u_shown`), growing with the shrinking and off at 1:1. `verify.py fidelity` samples a thin line as the compositor would: its unevenness falls from 43% to 23%. First build on the Quest, 1440p72: the user found the waves substantially reduced but the screen darker. It averaged encoded colour, which left thin bright strokes 36% of their light; averaging light instead leaves 100%, and the check now covers that. That first build took app GPU time (VrApi `App`) from 1.8 to 3.4-3.8 ms; the corrected one took it from 2.0-2.5 to 5.7-6.2 ms and kept 100% of the light, read back on the Quest. The user found it too soft and uncomfortable, so `shrink_smoothing` in `native_xr_renderer.gd` is now off by default. On one decoded desktop frame, sampled as the compositor would, contrast wobble and fine contrast were 12.0% and 100% unsmoothed, 5.0% and 74% with the installed filter's weights, and 5.8% and 89% with a five-tap filter with negative outer weights (0.70, 0.23, -0.08), at 103% of the light. The shaders now use such a filter (a windowed sinc, `shrink_window`: 1.6 soft, 3 crisp), still off by default. Crisper windows add light to thin strokes, 8% at 2 and 10% at 2.5, because black can't go below black; 1.6 stays within the check's 6%. A 2D desktop is now drawn once and shown to both eyes. On the Quest at 1440p72 (one desktop frame and 9 s of `App` time per level), off / 1.6 / 2 / 3 gave: whole-screen light 100 / 100.3 / 101.6 / 104.0%; contrast wobble 12 / 5.8 / 5.3 / 5.1%; fine contrast 100 / 81 / 84 / 89%; app GPU time 1.6 / 5.9 / 5.8 / 5.8 ms; late frames 1 / 0 / 0 / 0. Drawing once took smoothing-off time from 1.8-2.5 to 1.6 ms. Unsure when told which was on, the user then picked 3 over off in one blind comparison (labels assigned at random, four 7 s showings each); one pick could be chance. Since then a 2D SDR desktop is copied once to an sRGB texture and filtered from there, so the GPU does the light conversion (`SHRINK_FRAGMENT_SRC`; within 3 of 255 of the one-pass filter for 99% of values). HDR, depth, side-by-side, picture controls, CRT and colour key keep the one-pass filter. Bright overshoot is cut by a quarter, which on synthetic text brings light-on-dark from 107% to about 103%. The stroke check's limit went from 6% to 12%, since the version the user preferred scores 110%. On the Quest at 1440p72, two 9 s runs each: app GPU time 1.0-1.3 ms off and 1.6-1.7 ms on (5.8 before); whole-screen light 101%; contrast wobble 13% to 4.6%; fine contrast 81%, lower than the 89% measured before the overshoot cut, though the desktop and viewing distance were not the same; tears 1 off, 2 on. A second blind comparison, this build against off with letters reshuffled each round: the user picked smoothing in both rounds they judged and missed the third. On the Quest, app GPU time off / on: 1440p120 1.0 / 1.6 ms, 1440p144 1.0-1.6 / 1.6-2.2 ms, 4K72 1.9 / 3.2 ms; no clear change in late frames or tears (144 fps had 4 to 11 late frames per 8 s either way). At 4K, light stayed at 100%, wobble fell from 11.3% to 5.2% and fine contrast was 86%. Off by default: after longer use the user suspected slight eyestrain but wasn't sure, and the frame rate had changed from 72 to 144 as well. It covers 2D SDR desktops only: the one-pass filter is too slow, so HDR, stereo, depth, CRT and picture controls are not averaged. Further monitors, virtual ones included, were left out until 2026-12-29, when the user saw the waves on a virtual monitor; each now gets its own copy and the same filter (on a Quest 3 with two 2560 x 1440 screens at 120 fps, the user found the virtual one about the same as the main one; app GPU time 2.8 ms of the 8.3 ms per frame, no tears, not timed with smoothing off). Still to do: longer blind sessions judged on comfort, at one frame rate, before any default; then a fast version for those. The narrow filter is at its 1.9:1 limit at 4K.
- [x] **Desktop:** averaging past 1.9:1, 2026-12-29. A wider filter (`WIDE_FRAGMENT_SRC`, 13 stream pixels per axis in two passes) takes over there, at 120 Hz and below. Simulated on code text through the real shaders, sampled like the panel at many small head shifts, narrow against wide: at 2.34:1 shimmer 2.6 against 1.6 lightness steps (6.4 with none), contrast 100 against 103%, letters told apart 89 against 92%; at 3:1, 3.6 against 1.6 and 62 against 73%. One font, two sizes, a simple eye model, no video compression. On a Quest 3 (two 2560 x 1440 screens at about 2.4:1, 120 fps) the user found it "maybe mildly better". App GPU time rose from 2.8 to about 3.6 ms; whether a controller was in use for the 2.8 is unknown, so the cost could be 1.2 ms. At 207 Hz a frame lasts 4.8 ms, hence the limit.
- [x] **Desktop:** screen edges pulsing between smooth and jagged, 2026-12-29. A grey bar at the picture's left edge met the black bezel in a hard step, which the averaging did not reach. The stream was steady there (820 identical reads in 15 s). Averaged screens now fade into the bezel over about one panel pixel; with the bezel off they can't. `verify.py fidelity` measures the edge's wander: 0.168 to 0.023 panel pixels at 2.4:1. The user no longer saw the pulse, perhaps a very faint wobble. GPU cost at most about 0.05 ms, comparing readings with the controller in the same state.
- [ ] **Performance:** a controller in use adds about 0.5 ms of app GPU time on the Quest 3 (3.6 against 4.1 ms, following the `[HAND]` resting and picked-up log lines). Find out what draws it. Compare GPU times only with the controllers in the same state.
- [x] **Desktop:** drawing the screen into a 3D view for each eye instead of submitting a flat layer: tried and removed on 2026-12-27. In a blind test at 1440p120 on a Quest 3 (six rounds, 3174 x 3429 per eye, about one view pixel per panel pixel), the user called all four 3D-view rounds much worse, with the averaged picture and with mipmaps alike, and both flat-layer rounds good. It also raised app GPU time from 1.6 to 4.2 ms. The extra resampling is the likely cause. An earlier blind test the same day found averaging off worse than on, and no difference from softer averaging (window 1.6), a flat screen or passthrough off.
- [x] **Desktop:** is the remaining unsettled text ("like slight interference on an analog TV") caused by the stream? Probably not: it is mostly the headset shrinking the picture. On 2026-12-27 the user called three frozen and three live rounds the same (1440p120, averaging on), then with the screen at 2.5 m called one frozen round substantially better and the other "sort of shifted". They could tell when the stream froze, so neither test was blind. Freezing also stopped the averaging from following every head movement; that is fixed (it now holds until the shown size changes by 3%). Measured instead: ten decoded frames over 27 s, 312 still text tiles. One full refresh at the start, possibly set off by the capture, then under 0.1% of pixels changed between samples, by at most 4 levels. A flicker shorter than the 3 s between samples would be missed. The user then found the effect weaker with the screen pulled closer (not blind). Debug builds have `set_debug_hold` to repeat the test on still text: 1 redraws a kept picture, 2 stops drawing.
- [x] **Desktop:** try a 1920 x 1080 desktop and stream against 1440p with averaging: on 2026-12-27 the user saw little difference.
- [x] **Desktop:** why text looked less settled than in Virtual Desktop. Two causes on Nightfall's side, 2026-12-27 and 28, Quest 3, 1440p120 HEVC 160 Mbps: the screen was shown too small and too close. The saved screen (2.61 m wide at 2.67 m) spans about 1,400 panel pixels for 2,560 stream pixels; the user's Virtual Desktop screen spans about 1,870 (within 5-10%). At an equal 1,870 the user found the rocking weaker at 4 m than at 2 m, 8 m "clearly better" than 2 m when alternated three times, and 10 m "marginal at best" over 8 m. They could tell near from far, so this wasn't blind. Likely reason: seated head sway measured 0.6 mm rms sideways, 0.16 mm vertically, which moves the picture 0.44 panel pixels at 2 m and 0.11 at 8 m. Each screen now has its own width and distance in metres, shown while a corner or a grab bar is held and set exactly with the thumbstick then. They replaced a Screen Distance menu option that resized every screen to look the same, so it did not seem to move anything. For the same apparent size further away, raise both by the same factor. The main screen's distance moves the whole arrangement; another screen moves alone. Defaults are unchanged: one user so far.
- [x] **Desktop:** ruled out on the way. The stream: a known chart received from Linux Sunshine kept 99-100% of fine detail, with a mean letter error of 0.8-0.9 of 255 against 0.8 for uncompressed 4:2:0, and three captures were identical (still text only). The rocking also stayed with the picture frozen for 60 s, and on a flat screen. Refresh rate: both apps ran at 120 Hz. With averaging on, Notepad on a Windows host looked the same in both apps. Unexplained: Virtual Desktop's compositor time is about 4.9 ms against 0.7 ms.
- [ ] **Desktop:** choose a better default screen size and distance, tested by more people.
- [ ] **Desktop:** decide on the double-size picture (`set_debug_fine`, debug builds, off): simulated on sample code text it cut aliased detail from 36% to 17% with full sharpness, where averaging reaches 15% at 81%. Built, never looked at on a headset. Remove it if a larger distance is enough; it doubles the debug swapchain's height.
- [x] **Desktop:** repeat with the screen farther away (2.5 m, a 2.61 m screen, about 1.7 stream pixels per panel pixel) on 2026-12-27. Eight blind rounds, two of each: the user called both averaging-off rounds worse and no others. Softer averaging (1.6) matched the normal kind (3.0). Averaging is now on by default (Settings, Screens, Text Smoothing), but some unsettledness remains with it on.
- [x] **Desktop:** stop streaming below the monitor's resolution unnoticed. A host that sends no monitor manifest gets 1920 x 1080, which blurs a larger desktop. The test host does not report its monitor size in `serverinfo`, so the app cannot pick it. For such a PC the start page's Select Monitor button now names the size, and the page it opens lets the user change it before connecting.
- [ ] **Desktop and 2D games:** compare Auto's bitrate (24 Mbps at 1080p72, 48 at 1440p72) with higher ones on text, scrolling and fast motion. Auto uses the same rate for H.264, HEVC and AV1.
- [ ] **2D games:** record frame arrival, decode and presentation timing at 72, 90 and 120 fps. Count repeated and dropped frames, not average fps; see [#66](https://github.com/tB0nE/nightfall/issues/66).
- [ ] **VR games:** measure 100% against higher eye resolutions, 80 Mbps against higher bitrates, and supersampling, with encode, decode and end-to-end latency. Quest 3 renders 2048 x 2048 per eye by default; the panel is 2064 x 2208.

## P0: Preserve pixels and colour

- [x] Add a repeatable [rendered fixture suite](../../../test/render_fidelity.gd) with a JSON summary and border captures.
- [x] Replace the fixed compatibility shader inset with [per-plane texel bounds](../../../src/shaders/stream_sampling.gdshaderinc). Verify numbered borders at 1080p and 4K.
- [x] Isolate filtered side-by-side eyes and packed monitor samples in the compatibility fixtures. Check subsampled chroma separately.
- [x] Correct neutral chroma for all three 8-bit YUV layouts. Verify full and limited range separately.
- [x] Establish a stable paired Quest stream. Confirm the active renderer and record codec, range, bit depth, resolution, crop, eye layout and effects. For the debug APK, pass `--package app.nightfall.quest.debug` to `verify.py`.
- [ ] (AI 3D part parked) Verify [native XR sampling](../../../extensions/nightfall-xr/src/fast_xr_renderer_android.cpp) against decoded pixels. Test numbered borders and opposite-colour neighbours with scaling, cropping, stereo and depth warping. Require no added border loss or cross-monitor/eye contamination. The shaders pass [local fixtures](../../../test/native_sampling_fidelity.py) with RGBA external textures. They also match on a [Quest](../../../test/quest_native_fidelity.py), except that multi-stage depth warping, further packed screens' own layers and GPU cost are untested there.
- [x] Compare native neutral ramps with the decoded reference. Check black, grey and white for tint or range clipping without applying YUV conversion twice.
- [x] **Washed-out colours next to Virtual Desktop** (Quest 3, HEVC 8-bit SDR, limited BT.709), 2027-01-01. The picture is right: 16 colours and 17 greys, from a PC test pattern to the swapchain, are each within 1 of 255 (two 2560 x 1440 monitors sharing one 120 fps video; `quest_native_fidelity.py`). So range, matrix and transfer are correct, and full range wouldn't help. The apps differ in the colour space they name with `xrSetColorSpaceFB`, read from the headset's `SetClientAppColorspace` log line: Nightfall Rec.709 (the Godot OpenXR vendors plugin's default), Virtual Desktop 1.34.25 Quest, or Rec.2020 with "Increase color vibrance". Wider spaces make the headset stretch Rec.709 colours. Settings, Screens, Colours now offers Accurate (Rec.709, the default), Vivid (P3), Vivid Cool (Quest) and Extra Vivid (Rec.2020). The user noticed the bluer white of Quest (D75), hence P3, which keeps D65. Not checked: how closely Vivid Cool matches Virtual Desktop by eye, HDR, H.264 and AV1, and washed-out colours reported with Sunshine on Windows.

## P1: Text and renderer parity

- [ ] Compare the same frames on native and compatibility paths, first with effects off, then one at a time. Use aligned captures and PSNR/SSIM to identify where differences first appear.
- [ ] Compare chroma reconstruction across equivalent plane layouts using known sample positions, coloured glyphs and one-pixel lines. Separate encoder subsampling from shader error.
- [ ] Measure text shimmer at front-facing and oblique angles under repeatable head motion. Compare a 3840-pixel source at roughly 1600 projected pixels using MTF50, motion-compensated variance and GPU frame time.

## P2: HDR, depth and geometry

- [ ] Compare saturated HDR ramps before and after gamut conversion. **Conversion checked, real HDR video on the headset not**, 2027-01-01. The native HDR shader, run on the PC with 10-bit input, against the same formulas without lookup tables (`verify.py fidelity`, `hdr_*`): every PQ and HLG grey within 1 of 255, no tint, no step above 1, strong colours within 2 (one very bright cyan 2.6). Colours outside Rec.709 are clipped, which shifted hue by up to about 13° in BT.2020 greens and 9° in oranges. White at 203 nits comes out at 187 of 255. Delta E not computed. HDR never reached the headset: the Linux host reports no HDR whenever several screens share a video (`pipewire_multi.cpp`), so this needs a stream of one screen.
- [x] Dark gradients, 2027-01-01, Quest 3, two 2560 x 1440 monitors in one 120 fps HEVC video, desktop not in HDR. Of the 64 darkest greys (`quest_native_fidelity.py`), 8-bit video kept 55, with steps of up to 2; 55 is all limited range has codes for. The renderer adds no error. The HDR setting asks for 10-bit video, which the host also sends from an SDR desktop: 63 of 64 and no step above 1. The user saw clear banding in 8-bit and found 10-bit noticeably smoother. The stream kept 120 fps. Dithering in the app can't help 8-bit video, as the shades are lost in encoding; not tried for 10-bit.
- [x] Full-range video (`color_range = 1`): don't use it, 2027-01-01. The host sends it and the decoder reports it, but the Quest 3 still converts it as limited range: greys of 16 and below become 0, 240 becomes 255.
- [ ] (Parked: AI 3D) Measure final stereo displacement on a zero-shift plane and moving occlusion edges. Compare higher precision or zero-centred offsets only if errors survive refinement.
- [ ] Restore desktop XR verification. Compare per-eye calibration grids, pointer hits, bezels, controls and drop outlines on flat, cylindrical and spherical layouts. Record alignment error separately from unavoidable gaps between flat panels on sphere caps.

## P3: Sharpening

- [ ] Compare runtime, shader and blur-plus-sharpen modes with an unsharpened reference. Measure ringing, colour shifts and temporal stability, not preferred strength.

## Evidence log

**2026-12-27, local working tree, Godot 4.7 OpenGL compatibility, Mesa llvmpipe.**
Maximum errors below are absolute 8-bit channel differences at sampled points,
not whole-frame or headset measurements.

| Fixture | Before | After |
| --- | ---: | ---: |
| 1920 x 1080 borders | 67 | 0 |
| 3840 x 2160 borders | 144 | 0 |
| Filtered stereo seams, both modes | 110 | 0 |
| Packed chroma seams, three layouts | Not measured | 0 |
| Full-range grey | `#818081` | `#808080` |
| Limited-range grey | `#828282` | `#828282` |

**2026-12-27, local working tree, native XR warp shaders, GLES 3.1, Mesa llvmpipe.**
SDR and HDR shaders, each with external and 2D textures. "Before" uses the
committed shader with the crops the app sent it. Warping here is one uniform
shift from flat depth.

| Fixture | Before | After |
| --- | ---: | ---: |
| Side-by-side eye seams, both modes | 77 | 0 |
| The same, with a depth shift | 162 | 0 |
| Packed monitor seams | 0 | 0 |
| Packed monitor borders at 1:1 | 16 | 0 |

The shader now stays half a texel inside each screen and eye. That let the
packed-monitor crop become exact; it used to be shrunk by half a texel per side,
which resampled 1:1 screens.

**2026-12-27, Quest 3, debug APK `0.0.0-debug+10a73fa-dirty`, native XR renderer.**
Paired stream, `verify.py stream` passed. Nine further samples over about a
minute all read 72 fps for both stream and app.

| Setting | Value |
| --- | --- |
| Codec | HEVC Main, 8-bit, hardware decode, HDR off |
| Range | Limited, BT.709 (requested by the app, not read from the decoder) |
| Size, rate | 1920 x 1080, 72 fps, 24 Mbps |
| Crop, layout | One monitor, no crop, side-by-side off |
| Effects | AI 3D on, on-headset depth at about 16 Hz; CRT and colour key off |

**2026-12-27, Quest 3, same build plus the debug capture, SDR.** Twenty pictures of one
decoded frame, `test/quest_native_fidelity.py`. Crop, eye and shift cases are the
production shader drawn off-screen with those settings; "swapchain" is what
the headset was given. Differences are 8-bit levels.

| Check | Result |
| --- | ---: |
| Whole frame against decoded, maximum | 0 |
| Swapchain, each eye, against decoded, maximum | 0 |
| Half-frame crops and side-by-side eyes at 1:1, maximum | 1 |
| Colour added beside a seam: 1:1, scaled, shifted either way | 0 |
| Grey ramp, 17 steps: tint | 0 |
| Grey ramp: error against the pattern | 1 |

- The swapchain matched exactly, so depth had not started warping yet.
- The decoded frame already carries colour across the seam (up to 168 in red,
  three pixels wide), while luma is clean. 4:2:0 colour and the host's scaling
  can both cause this; the native shader does not add to it.
- The streamed monitor is larger than the stream (lines arrived at 75% size), so
  the host blurred the one-pixel lines. Text checks in P1 need a stream at the
  monitor's own resolution.

Run `/usr/bin/python3 tools/verify.py fidelity` for local pixel checks. See the
[testing guide](../../guides/agent-testing.md) for `unit`, `xr`, `quest` and
`stream`. Inspect `build/verify/<check>-<time>/summary.json` and retain the
relevant captures. Compare source, decoded frame, shader and composition output
where available. Record GPU cost before changing rendering defaults.
