# Keep unselected GPUs free (GPU selection and VFIO)

Status: started 2026-12-31. Since 2027-01-01 Meteor downloads a host with the patch
(`0.1.0-preview.8-gpu.1`, from [bcrew1375/Vibepollo](https://github.com/bcrew1375/Vibepollo/releases)).
That release streams on the Intel GPU (one short test). With both cards on NVIDIA's
driver and Intel selected, it and Meteor held only `renderD128`, and both VMs started
during a stream of two 1440p screens that stayed at 118–120 fps (2027-01-01). The results below are from a test build
of the same change. With both patches and the Intel GPU selected, neither process opens an NVIDIA GPU, idle or streaming, and both VMs start. With an NVIDIA
GPU selected, only that one is opened, and with `release_idle_gpus` it's given back
after the stream: tested with each of two cards. Native NVENC doesn't work while the
desktop is on the Intel GPU. PCVR opens every free NVIDIA GPU while a game runs (see PCVR).

Decided 2027-01-01: streaming should use the GPU that KDE draws the desktop on.
Encoding on another one isn't worked on further (see Limits).

A user streams on Intel and gives an NVIDIA GPU to a virtual machine. Meteor
0.9.3 and its host (preview.8) keep the NVIDIA device files open even with
`adapter_name = /dev/dri/renderD128` and `encoder = vaapi`, so the VM's safety
check rightly refuses to start.

## Who opens the NVIDIA GPUs

Found by reading the source at the shipped versions, then measured (below).

| Process | Code | Opens | Ignored the selection |
|---|---|---|---|
| Host | `host_stats.cpp`, `nvml_t::try_open` | NVML, at startup, until exit | yes: always GPU 0 |
| Host | `pyrowave_core.cpp`, `impl_t::init` | every Vulkan driver, in the encoder probe; the instance is kept until exit | only when picking the device, after every driver was open |
| Meteor | `ncnn.rs`, `start` | every Vulkan driver, at startup, until exit | same |

NVML fits the handles that survived the environment restrictions
(`/dev/nvidia0`, `/dev/nvidiactl`): none of those variables affect it.

### Measured on the user's PC (2026-12-31, unpatched, ordinary launch)

| Process | Device files held | NVIDIA libraries loaded |
|---|---|---|
| Host | `nvidia0` ×10, `nvidiactl` ×5, `nvidia-modeset`, `nvidia-cap2`, `renderD129` ×2, `renderD128` | NVML, the Vulkan driver, `libcuda` |
| Meteor | `nvidia0` ×26, `nvidiactl` ×4, `nvidia-modeset`, `renderD129` ×2, `renderD128` | the Vulkan driver |

- NVML and the Vulkan driver are loaded, as the source suggested. Which call
  opened each file hasn't been traced.
- NVIDIA's EGL library isn't loaded in either process at this point.
- Only the RTX 3060 was on NVIDIA's driver, so this says nothing about two
  NVIDIA GPUs at once.
- The host's log shows VA-API passing its checks, a non-NVIDIA EGL display and
  PyroWave found on Vulkan. NVENC was never tried.
- NVML loads `libcuda` itself: seen in a separate test program that only
  makes the statistics' NVML calls.

The same test program, with an idle Vulkan instance, accounts for every
device file the host holds:

| Device file | NVML | Vulkan instance | Sum | Host |
|---|---|---|---|---|
| `nvidia0` | 3 | 7 | 10 | 10 |
| `nvidiactl` | 1 | 4 | 5 | 5 |
| `nvidia-modeset` | 0 | 1 | 1 | 1 |
| `nvidia-cap2` | 1 | 0 | 1 | 1 |
| `renderD129` | 0 | 2 | 2 | 2 |
| `renderD128` | 0 | 1 | 1 | 1 |

With the variable the patch sets, the same Vulkan test held `renderD128`
only and loaded no NVIDIA library. Meteor's files match the Vulkan column,
apart from 19 more `nvidia0`, with its depth model running on the RTX 3060.

With the patched host (idle, same settings), the host holds `renderD128` only
and loads no NVIDIA library; the VA-API encoders and PyroWave are still found.

With both patches and a depth model on the Intel GPU:

| | Meteor | Host | Safety check, RTX 3060's VM |
|---|---|---|---|
| Idle | `renderD128` ×2 | `renderD128` | passes |
| Streaming | `renderD128` ×2 | `renderD128` ×11 | passes |

Neither loads an NVIDIA library. After the streams ended, the host was back to
one `renderD128` handle and the check still passed.

Host depth was switched off for these streams, so decoding for AI 3D on Intel
is untested. By the source, automatic decoding with an Intel GPU selected
tries VA-API, then software, and never NVDEC.

### Are both patches needed? (2026-12-31)

Yes. The first measurement had Meteor's depth model on an NVIDIA GPU, so the
original programs were measured again with it on the Intel GPU, the host set to
Intel, the RTX 4060 Ti on NVIDIA's driver, and nothing streaming:

| | `nvidia0` | `nvidiactl` | `nvidia-modeset` | `nvidia-cap2` | `renderD129` |
|---|---|---|---|---|---|
| Original Meteor | 7 | 4 | 1 | 0 | 2 |
| Original host | 10 | 5 | 1 | 1 | 2 |

The safety check refused to start the RTX 4060 Ti's VM and named both programs,
so either one alone blocks it. Choosing an Intel depth model only takes Meteor
from 26 to 7 `nvidia0` handles. What's left matches an idle Vulkan instance:
the original opens every driver before it looks at the chosen GPU.

### Starting the VMs (2026-12-31, both patched)

The RTX 3060's VM started with the unmodified safety check, while Meteor and the host were
running. The GPU went from NVIDIA's driver to `vfio-pci` in about a second, and
both programs held only `renderD128` afterwards.

The start then took several minutes. By then the GPU had already changed
drivers, and the PC was short of memory: no swap, 5 to 7 GB available, and the
other VM running. That's the likely cause, not a proven one.

The user then stopped and started the RTX 4060 Ti's VM. After that, a stream
through Meteor and a reconnect both worked: picture at 120 fps, sound, keyboard
and trackpad. With that stream and both VMs running, Meteor still held only
`renderD128` ×2 and the host `renderD128` ×11. Neither had been restarted since
before the first VM started.

### Switching back to NVIDIA (2026-12-31, RTX 4060 Ti)

- Meteor asked for a restart, then loaded its depth model on the RTX 4060 Ti.
- The host refused with "Failed to initialize a video encoder on the selected
  adapter" and didn't switch to another GPU. The PC's EGL setting (see Limits)
  hides the library NVENC needs. A separate program with the same setting fails
  with the same error, and works without it.
- With that setting overridden for the host alone (`host_env` in `meteor.toml`),
  the host accepts NVENC and starts the stream, but the picture stays black and
  the stream ends after about a second. The session packs two screens. With the
  desktop on the Intel GPU, their frames arrive in normal memory, which
  `pipewire_multi.cpp` doesn't support for NVENC ("native device creation failed
  3 times"). The patch doesn't touch that file. The unpatched host wasn't tried.
- Still untested: NVENC with a single screen, which the host does support across
  GPUs, and NVENC with the desktop on an NVIDIA GPU.

### Back on Intel, with NVIDIA's EGL library visible (2026-12-31)

The test PC normally hides that library from every program, which could have
helped the earlier results. With it visible to the host, the RTX 4060 Ti on
NVIDIA's driver and a stream running, the host loaded `libEGL_nvidia` but held
only `renderD128` ×11. Meteor held `renderD128` ×2 and no NVIDIA library.
Switching from NVIDIA back to Intel therefore frees the GPU after a restart.

## The change

- **Host statistics:** NVML stays closed when `adapter_name` is another
  vendor's GPU, and reports the selected GPU when it's an NVIDIA one.
- **Host PyroWave:** NVIDIA's Vulkan driver is hidden from the loader while
  the instance is created, if neither `adapter_name` nor the captured GPU is
  NVIDIA's. The variable is removed again, so launched games see every GPU.
- **Host encoder:** with an Intel or AMD `adapter_name`, automatic selection skips
  NVENC, and choosing NVENC is an error that names the conflict. Before, NVENC ran
  on the first NVIDIA GPU whatever `adapter_name` said. To encode on NVIDIA with
  the desktop on another GPU, `adapter_name` must be the NVIDIA GPU.
- **Host, selected GPU missing:** NVENC no longer replaces it with another
  NVIDIA GPU, and the log says which GPU isn't available.
- **Meteor:** with an Intel or AMD GPU chosen in Depth model configuration, ncnn gets
  that vendor's driver directly.

Nothing changes without an explicit choice. The host part is
[gpu-selection-vibepollo.patch](gpu-selection-vibepollo.patch), against
`meteor-vibepollo-v0.1.0-preview.8` (26b9227).

## Limits

- Keeping the NVIDIA GPUs that weren't chosen closed needs Landlock (Linux
  5.13). Without it, both programs log a warning and open all of them. Meteor
  chooses by name, so it can't tell two cards of the same model apart.
- With the desktop on another GPU, KWin's pictures arrive in normal memory, which
  the host's native NVENC doesn't take ("native device creation failed 3 times").
  `encoder = nvenc_legacy` does, but only for one screen: `pipewire_multi.cpp` packs
  several screens for NVENC only when the desktop is on an NVIDIA GPU. Adding a
  virtual screen then ends the stream with "Failed to initialize a video encoder on
  the selected adapter". This won't be changed
  ([#41](https://github.com/bcrew1375/nightfall/issues/41)): every picture would have
  to be copied between the GPUs, up to about 3.5 GB/s for two 1440p screens at 120 fps.
  Instead, run the desktop on the GPU that encodes. KWin draws on the first usable GPU
  in `KWIN_DRM_DEVICES`, e.g. `/dev/dri/card0:/dev/dri/card1`, read at login (from the
  KWin 6.8.4 source). GPUs that aren't listed can't show a monitor, and card numbers can
  change after a reboot. NVIDIA's EGL library must be visible to KWin, and the desktop
  keeps that card in use, so its VM can't start. Not tested on the PC.
- With the depth model's NVIDIA card in a VM, Meteor doesn't load the model on
  another card, but it still opens CUDA on the remaining one to decode.
- NvFBC capture (X11) still opens every NVIDIA GPU.
- The Vulkan loader must be 1.3.234 or newer; older ones ignore the variable.
- On a PC with Intel, AMD and NVIDIA GPUs together, Meteor still opens every
  driver: it can't list the third GPU without its driver.
- EGL isn't changed. With NVIDIA's EGL library visible, the host loads it but
  opens no NVIDIA device file (see above). That was measured with the desktop on
  the Intel GPU; a desktop on an NVIDIA GPU uses that GPU anyway.
- A changed GPU needs a restart of Meteor or the host.

## Checked without the hardware

- Meteor: the Rust tests; ncnn 20260526 loads one driver when given its path,
  and every driver when the path is wrong (so Meteor checks it first).
- Host: the selection tests; the statistics code against a stand-in NVML; the
  driver filter with Vulkan loader 1.4.328 and a stand-in NVIDIA driver. The
  full host builds with the release script (2026-12-31).

## Building the host for a test

The **Meteor host (Linux)** workflow in bcrew1375/Vibepollo builds the release that
Meteor downloads. Its summary lists the version, size and SHA-256 for
`meteor/src/host/install.rs`. To build one on a PC instead, with Docker:

```sh
git clone --depth 1 --recurse-submodules --shallow-submodules \
  -b meteor-vibepollo-v0.1.0-preview.8 https://github.com/tB0nE/Vibepollo vibepollo-gpu
cd vibepollo-gpu
git apply /path/to/nightfall/docs/plans/active/gpu-selection-vibepollo.patch
BUILD_VERSION=2.0.0 bash packaging/meteor/build-release.sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/src:rw" -w /src \
  -e METEOR_HOST_VERSION=0.1.0-preview.8-gpu \
  nightfall-meteor-host:ubuntu22.04 python3 packaging/meteor/package-release.py
```

The host is then in
`.build-cache/meteor-host-release/Meteor-Vibepollo-0.1.0-preview.8-gpu-linux-x86_64/`.
Set `host_binary` in `meteor.toml` to its `bin/vibepollo`. Removing the line
goes back to the managed host.

## Left to do

- Not tested: a paused session (it should keep the card), native NVENC with
  the desktop on an NVIDIA GPU, AI 3D from Meteor on the RTX 4060 Ti, AMD (no such
  GPU on the test PC), PCVR with a real game and the headset.
- PCVR doesn't keep the unused NVIDIA card closed, and has no setting to choose one.
- AI 3D with Meteor's depth model on the Intel GPU looked fine in a short test
  (2027-01-01). Meteor held `renderD128` ×3, against ×1 with an unavailable card
  chosen.
- It's slow there. With two 1440p screens at 120 fps captured and encoded on the same
  Intel UHD 770 (2027-01-01), Meteor sent 6–7 depth maps a second, each 170–260 ms after
  its frame. The headset's own model ran at 20 a second (36–39 ms each), so it's the
  better choice in this setup.
- In that test Meteor's depth stopped after at least 20 s, and the headset changed to its own model
  0.4 s later. The cause is unknown. The user had changed nothing. It was 10 s after the RTX 4060 Ti went to
  its VM and 4 s before the RTX 3060 did. Meteor's log wasn't checked.

## PCVR

PCVR needs an NVIDIA or AMD GPU; it can't use the Intel one, and the GPU selection
doesn't cover it. Measured with `verify.py pcvr --encoders nvenc` (hello_xr, no headset;
installed runtime 69afc0b2, 2027-01-01), sampling the device files of the programs it
starts. All three runs passed:

| Cards on NVIDIA's driver | Opened | Encoded on | Held 3 s after it |
|---|---|---|---|
| RTX 3060 | RTX 3060 | RTX 3060 | nothing |
| RTX 3060; the other one returned during the run | RTX 3060 | RTX 3060 | nothing |
| both | both | RTX 4060 Ti | nothing |

So PCVR works with the other card in a VM. Started with both free, it blocks both
until it ends, so a VM that should run alongside must be started first. Meteor checks for a GPU once per headset
connection, so the headset has to reconnect after a card was freed (from the source).

The check needs `c++`, `rustc`, the folder `.build-cache/meteor-xr`, and hello_xr
(`tools/build_support/build_hello_xr_probe.sh`).

## Both NVIDIA cards on NVIDIA's driver

Measured on 2026-12-31 with a small test program per library, not with Meteor
or the host. "Both" means the RTX 4060 Ti and the RTX 3060, whichever one was
chosen.

| Library | Cards held in use | After closing it |
|---|---|---|
| NVML | both | none |
| NVML, no attach | none, but it can't report on a card | none |
| Vulkan | both | none, in 0.01–0.03 s |
| CUDA | both | still both, until the process exits |
| CUDA with `CUDA_VISIBLE_DEVICES` | the chosen one | still that one, until the process exits |
| Vulkan with the other card hidden (mount namespace) | the chosen one | none |

Then each library was opened from a thread that Landlock refuses the other
card's device files. NVML, CUDA, Vulkan and EGL all worked, separately and in one
process, with either card chosen, and held only that card. A Vulkan device made
on an ordinary thread afterwards didn't open the other one either. EGL opens both
cards otherwise, and like CUDA keeps what it opened until the process exits.

What follows from this:

- While idle, NVML and Vulkan could be closed inside the running process, but
  CUDA and EGL need it to exit.
- During a stream, one refused thread per library keeps the other card free.

### NVENC and NVDEC need more (2026-12-31)

The first stream on the RTX 4060 Ti with both patches (`nvenc_legacy`) had a
picture, and Meteor held nothing. But the host held one `/dev/nvidia1` handle, and
the safety check rightly refused to start the RTX 3060's VM. Encoder sessions weren't
opened from a refused thread. A test program using the host's own `gpu_fence.h`,
driver 620.85.02:

| Session opened | RTX 4060 Ti chosen | RTX 3060 chosen |
|---|---|---|
| as usual | opens both cards | opens both cards |
| on a refused thread | only the chosen one | fails: "unsupported device" (NVDEC: "no device") |
| on a refused thread, with the other card left out of the driver's list | only the chosen one | only the chosen one |

Encoder and decoder behave the same. Each new session opens both cards again;
encoding 60 frames afterwards on an ordinary thread opens nothing more. Closing
the session closes the other card.

The failure is a fault in NVIDIA's driver since version 570: both libraries always
open the listed GPU with the lowest UUID
([nvidia-container-toolkit#1249](https://github.com/NVIDIA/nvidia-container-toolkit/issues/1249)).
No version is known to fix it. So the programs define their own `ioctl()`, which
passes every call on and shortens the driver's answers 0x201 and 0x214, only on
the refused thread. Nothing outside the two programs changes. That part
(`card_list`) can go once a driver has the fault fixed; the refused thread is needed
either way.

### Both cards in real streams (2026-12-31, with `card_list`)

Meteor with `release_idle_gpus`, the host with `encoder = nvenc_legacy`, desktop
on the Intel GPU, driver 620.85.02, the safety check unchanged:

| Card selected | While streaming, Meteor and host hold | Other card's VM started during the stream |
|---|---|---|
| RTX 4060 Ti, no host depth | `nvidia0` only | yes, `vfio-pci` within a second |
| RTX 3060, AI 3D from Meteor (NVDEC, CUDA, ncnn) | `nvidia1` only | yes, `vfio-pci` within a second |

Both programs held nothing about 42 s after each stream (since shortened, see below). The RTX 4060 Ti's VM
then started too; an attempt before that had been refused. The RTX 3060's card went
back to NVIDIA's driver when its VM shut down during a stream.

The `--list-gpus` process still opens every card, for about a second, when Meteor
starts and when the model window opens. A VM started in that second is refused.

## Releasing the cards while idle

Meteor's part is written (`release_idle_gpus`, off by default):

- `gpu_fence.rs`: opens ncnn/Vulkan, CUDA and each NVDEC decoder without access to
  the NVIDIA cards that weren't chosen. This doesn't depend on the setting.
- `ncnn.rs`: with the setting, ncnn stays closed until a headset asks for depth.
  The menu's GPU list comes from a short-lived `--list-gpus` process.
- `depth.rs`: a model that has loaded once is offered to headsets by its saved
  size, and loads for the first depth client.
- `gpu_idle.rs`: restarts Meteor, and its host with it, after a stream that left
  an NVIDIA device open: 3 s after its built-in host has no session left. The app ends
  the session and starts the next one 0.5 s later for some screen changes, hence the
  wait. A separate host can't be asked: 10 s after the proxy sees the stream as over,
  which takes 30 s without packets (`UDP_FLOW_IDLE`). For 10 s after that restart
  the proxy holds connections until the host listens, so a quick reconnect works.
  On the PC the card was free 7 to 8 s after Disconnect, twice, and reconnecting 11 s
  after it worked. For about 2 s Meteor itself is gone and a connection fails. It asks the host's `/api/session/status` first: a
  paused session, or no answer, puts the restart off.

Checked in the container with software Vulkan and a stand-in device file: load,
restart, idle with nothing open, load on request, restart after it, and no
further restarts; a model that can't load restarts Meteor once, not repeatedly.
On the PC, see the table above.

The host's part is in the patch. `METEOR_RELEASE_IDLE_GPUS=1` in its environment,
which Meteor sets, tells it about the setting:

- `gpu_fence.h`, `gpu_open.cpp`: NVML, CUDA, Vulkan, EGL/GBM and each NVENC session
  are opened without access to the NVIDIA GPUs that aren't `adapter_name`. The chosen card is then
  CUDA's only device, number 0, which is the one NVENC uses. This doesn't depend
  on the setting.
- `encoder_probe_process.h`: the encoder test runs in a second instance of the
  host that reports its result and exits. Its log is `encoder-test.log`, next to
  the host's. If it crashes, or takes over a minute, the host tests by itself as
  before. A test for a stream that's about to start always runs in the host.
- `host_stats.cpp`: NVML opens with the first stream. The GPU's name comes from
  `/proc/driver/nvidia`.

A refused thread can't run setuid programs, so both programs load `nvidia-uvm`
with `nvidia-modprobe` first if it's missing; CUDA would do that itself.

Checked in the container: the unit tests (selection, a real Landlock refusal,
the test process with failures and a timeout), a syntax check of the changed host
files that open GPUs, test encoders or start the host, and that the patch
applies. Built and run on the PC, see the table above.
