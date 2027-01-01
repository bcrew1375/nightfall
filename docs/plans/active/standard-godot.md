# Move the Quest app to standard Godot

Status: proposal, 2027-01-01. Nothing here is built or tested; it comes from
reading Nightfall's source, Godot 4.8 and Godot's development branch.

Nightfall's Quest app needs a modified Godot engine: six patches in `patches/`,
compiled into the Android runtime. Every Godot upgrade means re-checking the
patches and compiling again, and a fresh checkout can't build an APK without a
long compile or someone else's engine.

**Proposal:** upgrade to Godot 4.8 and replace the patches with add-on code, if
one experiment passes. That experiment is step 1, because the faster display
path is the only part with no clean replacement.

Until then, release APKs can use the engine from the official 0.9.3 release
(`tools/build_support/fetch_release_engine.sh`), so this isn't urgent.

## What each patch needs

| Patch | In Godot 4.8? | Replacement |
|---|---|---|
| `gles3-render-target-override`: stops a crash when a second browser screen closes | Yes; it was copied from Godot | Upgrade to 4.8 |
| `compositor-filter`: sharpening and supersampling | No | The Meta add-on (GodotOpenXRVendors) has the same filters, as layer properties |
| `equirect-bands`: sphere screens wholly above or below eye level | No | Submit those layers from `extensions/nightfall-xr`, which already draws video this way |
| `ahb`: Android video frames in Vulkan without a copy | No | Probably none: the Quest app runs on OpenGL, where the stream code skips it |
| `projectionless`, `projectionless-lifecycle`: the faster display path | No | No direct one; see below |

The mouse-click workaround in `GodotApp.java` is separate. It doesn't need a
modified engine, and can go once Nightfall uses a Godot release with
[godot#126438](https://github.com/godotengine/godot/pull/126438) (planned for 4.9).

## The faster display path

Godot draws an image for each eye every frame and always sends it to the
headset. Nightfall's screens and menus are separate OpenXR layers, so that image
is usually empty. The patches skip drawing and sending it. 3D environments turn
it back on.

An add-on can add layers, but has no supported way to leave Godot's out. Turning
off `use_xr` on the viewport doesn't work either: with no eye image, Godot sends
no layers at all.

| Option | For | Against |
|---|---|---|
| **A. Keep the image, but make it tiny**, with `render_target_size_multiplier` or the render region | Standard Godot, little code | Still costs a render pass and a layer; the cost on Quest is unknown |
| **B. Add an off switch to Godot** | Cleanest result | Needs Godot's agreement. It [doesn't take features from new contributors](https://contributing.godotengine.org/en/latest/development/contribution_rules.html#no-features-from-new-contributors), so it needs someone with a history there |
| **C. Keep only these two patches** | No loss | Still a custom engine, though easier to maintain |

Try A first. If it costs too much, use C while looking for someone to propose B.

Known differences with A:

- **Lost tracking:** the patches keep showing layers when the headset has no
  valid head position. Standard Godot sends none, so screens would disappear.
- **Blending:** the eye image sits at layer order 0, so it must stay fully
  transparent over passthrough and over layers behind it.
- **Environments:** they need the full-size image, so the size has to change on
  entering and leaving one.

The only saving measured so far is on a Steam Frame, where skipping the image cut
Nightfall's GPU work by 22% ([details](../../guides/steam-frame.md)). That was with
the full-size image, on a different renderer, so it doesn't predict the result on
Quest.

## Steps

Each step works on its own, and the current engine keeps working until step 5.

1. **Measure option A** on the current engine, on a Quest 3. Compare
   projectionless with a tiny eye image: same stream, same screens, same refresh
   rate, several alternating runs. Record GPU time, missed frames and latency,
   and check passthrough, environments and lost tracking.
   **Stop here if it's clearly worse**, and choose between B and C.
2. **Move the filters** to the Meta add-on. Check that sharpening looks the same
   and still turns on and off during a stream.
3. **Move the sphere bands** to `nightfall-xr`. Check menus and multiple screens
   on the sphere grid, not just video. This is probably the largest step: these
   layers show Godot viewports, which `nightfall-xr` doesn't do for them today.
4. **Confirm the Vulkan frame patch is unused** in the Quest app, then drop it.
5. **Upgrade to Godot 4.8:** editor, export templates, `godot-cpp`, the Meta
   add-on and every version pin. Re-test browsers, multiple screens, USB Link,
   PCVR and on-device depth, then remove the patches and the engine build.

## Risks

- **Merging with the original project.** It maintains the current patches. Doing
  this only in the fork makes later merges harder, so it's best agreed with
  tB0nE, or done after they move to 4.8.
- **Steam Frame** uses the same display path through its own Linux arm64 engine.
  It needs its own measurement before the patches go.
- **Godot 4.8 may bring its own regressions.** Keep that upgrade separate from
  the other steps so problems can be traced.

## Decision needed

Whether to run step 1. It needs a headset session and a small test setting, and
commits to nothing else.
