# Keep unselected GPUs free (GPU selection and VFIO)

Status: started 2026-12-31. With both patches and the Intel GPU selected, neither
process opens an NVIDIA GPU, idle or streaming, and both VMs start. NVENC with
several screens doesn't work while the desktop is on the Intel GPU. AI 3D from
the host, single-screen NVENC and PCVR are still to be tested.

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
- **Host encoder:** a chosen encoder other than NVENC no longer falls back to
  NVENC when another GPU is selected, or the selected one is missing.
- **Meteor:** with an Intel or AMD GPU chosen in Depth model configuration, ncnn gets
  that vendor's driver directly.

Nothing changes without an explicit choice. The host part is
[gpu-selection-vibepollo.patch](gpu-selection-vibepollo.patch), against
`meteor-vibepollo-v0.1.0-preview.8` (26b9227).

## Limits

- Between two NVIDIA GPUs: NVIDIA's Vulkan driver and CUDA may open both, and
  native NVENC and NVDEC always use CUDA device 0. Choosing one NVIDIA GPU
  while the other goes to a VM isn't solved here.
- `encoder` left automatic still tries NVENC first, whatever `adapter_name`.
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

Needs Docker and the host's source:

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

1. With both NVIDIA GPUs on NVIDIA's driver, repeat the measurement.
2. On NVIDIA: NVENC with one screen, depth in a stream, decoding, PCVR.
3. AI 3D from the host, decoding on the Intel GPU.
