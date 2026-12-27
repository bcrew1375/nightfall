# Nightfall VR development container

Drop this entire `.devcontainer/` directory in the root of a Nightfall Git checkout (next to `project.godot`, `build.sh`, `meteor/`). Designed against snapshot `7ea40e6900b6d8316a0a26a6a1737f2e40c6689b` dated 2026-12-26. No application source or input behavior is changed.

## Starting

1. Use Docker and the VS Code Dev Containers extension on an x86-64 Linux host, or create a GitHub Codespace from the checkout after committing this directory.
2. Open the **repo root**, then select **Dev Containers: Reopen in Container**. First image creation downloads Android SDK/NDK, official Godot editor and export templates, Rust, vcpkg, and desktop tools. Accept Android SDK license terms if you choose to build the image; the Dockerfile invokes sdkmanager's license acceptance.
3. In an integrated terminal run `nf-dev doctor`. Missing models/plugins are reported, not fabricated, and do not prevent setup or source editing.
4. Use `nf-dev import` to register Godot global classes. In-editor projects should use **Godot 4.7**, not a newer version.

Use a machine with 16 GB RAM minimum for compiling; 32 GB+ recommended for the full patched toolchain, and reserve roughly 60–100 GB of free disk for the SDK, caches, Godot engine, vcpkg dependencies and build artifacts. These are planning estimates, not measured image sizes. Parallelism defaults to eight jobs; adjust NIGHTFALL_BUILD_JOBS, CMAKE_BUILD_PARALLEL_LEVEL and CARGO_BUILD_JOBS to suit the machine. Engine compilation and first vcpkg/Cargo builds can take considerable time. Downloads need internet access to Google, GitHub, crates.io, PyPI and dependency mirrors.

## What's provided

- Ubuntu 22.04 amd64 (glibc 2.35, matching Nightfall's Linux build baseline)
- Official Godot 4.7 stable editor verified against the repository CI's SHA-256, plus matching stock export templates
- Android SDK platform 36, build-tools 36.1.0, NDK 29.0.14206865, adb, OpenJDK 17
- GCC, Clang/clangd, GDB/LLDB, CMake 3.31.10, Ninja, SCons 4.9.1, vcpkg
- Rust stable and Android aarch64 target, rustfmt and Clippy; Cargo and Gradle caches
- Python, FFmpeg, native test development libraries, headless Godot testing and optional noVNC desktop
- The same patched-engine workflow as upstream. Stock Godot **is not** a substitute for the custom Quest runtime.

The Android command-line tools revision is specified in the Dockerfile. Rust stable, apt packages, platform-tools and vcpkg HEAD are rolling inputs; pin Rust and vcpkg using Docker build args RUST_TOOLCHAIN and VCPKG_REF if your team needs exact rebuilds. Stock export templates are fetched from the matching official release; the editor hash is pinned, the template hash is not. Source pins and runtime build stamps are always checked by upstream tooling. No dependencies are fetched at every container startup.

## Daily workflow

| Command (run from repo root) | Purpose |
| --- | --- |
| `nf-dev doctor` | Toolchain and APK asset inventory |
| `nf-dev import` | Import Godot project without XR |
| `nf-dev gdscript-test` | Parse and run GDScript tests |
| `nf-dev native-test` | Native C++ unit tests |
| `nf-dev meteor-test` | Meteor Rust tests, no optional inference runtime |
| `nf-dev meteor-build` | Meteor CPU/control-plane release build |
| `nf-dev test` | Repo parse, verify.py unit, and native unit tests |
| `nf-dev stream-linux release` | Build desktop client streaming extension locally |
| `nf-dev stream-android release` | Rebuild Quest streaming extension |
| `nf-dev stream-android debug` | Debug streaming extension |
| `nf-dev bootstrap --sources-only` | Fetch exact Godot/godot-cpp revisions and apply upstream patches |
| `nf-dev bootstrap` | Compile patched editor, bindings and both Quest runtimes |
| `nf-dev android-debug` | Rebuild stream libraries and package debug APK |
| `nf-dev android-dev` | Rebuild stream release library and package optimized dev APK |

Example targeted input-handler regression after import:

```sh
godot --headless --xr-mode off --path . --script test/test_physical_clipboard_input.gd
```

Inspect `build/verify/<check>-<time>/summary.json` after verify.py runs. For first Cargo compile, running `nf-dev meteor-test` separately avoids verify.py's fixed 30 minute subprocess limit. The container deliberately does not attach Docker's socket. The upstream Linux export wrapper invokes Docker again; run `./build.sh --linux` or `--appimage` on the host instead if packaging a distribution build, or use the container-produced native extension for local editor work. Desktop native build defaults to no local AI depth to avoid a large TFLite/ncnn dependency build; set NIGHTFALL_LOCAL_DEPTH=ON before building for that feature. For editor use, ensure the debug mapping exists by building `nf-dev stream-linux debug` or following upstream's documented release library symlink approach.

## Quest APK prerequisites (not present in the supplied source ZIP)

- Install the **GodotOpenXRVendors** addon into `addons/godotopenxrvendors/`, with descriptor, matching debug/release arm64 libraries and corresponding Meta AARs. Use the Godot Asset Library from the graphical editor, or copy the version used by your own working checkout; upstream's Steam Frame guide mentions 5.2.0. Verify with `nf-dev assets debug` and `nf-dev assets release`.
- The five Android TFLite exports are gitignored. Bring them from a working checkout or follow the model acquisition/conversion instructions in **models/README.md**. `nf-dev assets` lists their exact required paths. The custom LiteRT AAR and PyroWave binary are already in the supplied repo. No dummy models, private release keys, or modified build stamps are supplied.
- Keep the real Git history/tags if you need accurate APK versioning.
- Use the upstream bootstrap to obtain the patched runtime and custom godot-cpp; do not copy a fabricated stamp.

After assets are present:

```sh
nf-dev bootstrap                 # once, long-running; cached in repo .build-cache/
nf-dev import
nf-dev android-debug             # Nightfall-Android-arm64-v8a-debug.apk
```

The current streaming descriptor references the release stream library even in a debug APK; the upstream packaging script checks that a debug library exists as well. The helper therefore builds **both** streaming variants for a debug APK without changing either descriptor or upstream packaging policy. If you already have a valid patched release runtime and an optimized dev signing configuration, `nf-dev android-dev` builds the optimized dev variant. Upstream requires `.env` with your own keystore; never commit it. Debug and release packages/signatures may differ; never uninstall a working app simply to install a new build. Keep the debug keystore volume to avoid changing debug signatures on rebuild.

## Graphical editing

In one integrated terminal:

```sh
nf-desktop
```

Open the **private** forwarded port 6080 and visit `/vnc.html` (click Connect). In another terminal:

```sh
nf-dev editor
```

This starts Godot in compatibility rendering, with XR disabled, via a virtual X11 display. Mesa software rendering is sufficient for basic editing; this is not a VR headset emulator or a performance benchmark. The VNC server and websocket gateway bind to container loopback and rely on private VS Code/Codespaces forwarding for access; do not expose or make port 6080 public. Ctrl-C on the nf-desktop terminal stops the desktop. For a separate non-XR app run:

```sh
DISPLAY=:99 godot --path . --xr-mode off --rendering-method gl_compatibility -- --nf-no-xr --nf-dev-bridge --nf-dev-bridge-port=47951
```

The development bridge can evaluate code: keep it private and forward 47951 only if needed. Some UI paths require a desktop native extension and vendor plugin. Actual XR rendering, compositors, passthrough, NVENC, VA-API, and GPU timing need a suitable host/runtime and real headset (see docs/guides/agent-testing.md). GPU/USB devices and host networking are deliberately not granted by default.

## Quest deployment from Arch Linux / local container

Use the Quest developer mode and authorize ADB on a trusted LAN. Prefer deploying from your host with its existing USB adb; the APK is written into the shared repo:

```sh
# On Arch host, NOT the container:
adb devices
adb install -r Nightfall-Android-arm64-v8a-debug.apk
```

Alternatively, if supported by the headset, authorize USB ADB on the host, run `adb tcpip 5555`, then from a **local** container use `adb connect HEADSET_IP:5555` and `adb devices`. Do not expose ADB to the internet. To return to USB use `adb usb` before disconnecting. Wireless debugging availability varies by headset firmware; Codespaces typically cannot reach your LAN or attached USB headset directly. Download the APK and use the host for deployment in that case.

`python3 tools/quest.py --help` shows diagnostics, logs, launch and bridge forwarding. Set the package/serial explicitly when necessary (debug package differs). The container preserves existing settings/pairings by not invoking installation or app restarts automatically.

## Persistence and isolation

- Project checkout, .godot, .build-cache and native build trees are in your workspace across rebuilds. Keep them out of Git.
- Named volumes persist Gradle, Cargo registries/git, vcpkg binary archives and .android debug/ADB keys. The SDK, toolchain, and tools are in the image.
- If an existing volume has permissions from an older UID, correct **that volume only**, not the whole host checkout. If this is a Codespace rebuild that discards Docker volumes, back up your debug key securely first.
- No host root mounts, privileged mode, Docker socket, automatic USB access, or automatic headset operations; the dev user has sudo inside the container only.
- On Arch, run full GPU/hardware regression checks on the host, or explicitly configure NVIDIA Container Toolkit/device and graphics mounts for a separate local configuration. The Mesa configuration is intentionally vendor-neutral.

## Validation status

Configuration and shell/Python scripts were checked statically and helper behavior exercised with mocked tooling. The execution environment used to create these files provided no Docker daemon and could not fetch all external dependencies, so the image, full SDK installs, pinned engine compilation, real APK export, and headset/GPU tests remain to be validated on your machine. This is a ready-to-try configuration, not a prebuilt or fully qualified container image.
