//! Keeps NVIDIA's libraries off the NVIDIA GPUs the user didn't choose.
//!
//! NVIDIA's Vulkan and CUDA libraries open every GPU their driver runs,
//! whichever one is used, which stops a virtual machine from taking the
//! others. They have no common setting for it, but they do without a GPU
//! whose device files they may not open. So they're opened from a thread that
//! Landlock (Linux 5.13) refuses those files; threads it starts are refused
//! them too, and the rest of Meteor isn't affected.
//!
//! NVDEC opens them with every decoder, so those are created there too. It
//! also needs a second measure, see `card_list`.

use std::path::PathBuf;
use std::sync::Mutex;

static CHOSEN: Mutex<Option<String>> = Mutex::new(None);

/// The NVIDIA GPU chosen by name; None for Auto, or another vendor's.
pub fn choose(gpu: Option<&str>) {
    if let Ok(mut chosen) = CHOSEN.lock() {
        *chosen = gpu.map(str::to_string);
    }
}

/// The NVIDIA GPU chosen by name.
#[cfg(all(target_os = "linux", not(test)))]
pub fn chosen() -> Option<String> {
    CHOSEN.lock().ok()?.clone()
}

/// Runs `open`, which opens an NVIDIA library, without access to the other
/// NVIDIA GPUs. Without a choice, or if that can't be done, as usual.
pub fn run<T: Send>(open: impl FnOnce() -> T + Send) -> T {
    #[cfg(target_os = "linux")]
    {
        let chosen = CHOSEN.lock().ok().and_then(|c| c.clone());
        let cards = cards();
        let others = chosen.as_deref().map(|gpu| others(gpu, &cards)).unwrap_or_default();
        if !others.is_empty() {
            load_nvidia_uvm();
            return std::thread::scope(|scope| {
                scope
                    .spawn(|| {
                        match landlock::refuse(&others) {
                            Ok(()) => {
                                card_list::hide(cards.iter().filter(|card| Some(&card.name) != chosen.as_ref()).map(|card| card.id).collect());
                                log::info!("Using only {}: {} other GPU device files stay closed", chosen.as_deref().unwrap_or_default(), others.len());
                            }
                            Err(err) => log::warn!("Can't keep the other NVIDIA GPUs closed: {err}"),
                        }
                        open()
                    })
                    .join()
                    .unwrap_or_else(|panic| std::panic::resume_unwind(panic))
            });
        }
    }
    open()
}

/// Loads the kernel module CUDA needs, if it isn't. CUDA does this itself with
/// a setuid program, which a refused thread can't run.
#[cfg(target_os = "linux")]
fn load_nvidia_uvm() {
    if !std::path::Path::new("/dev/nvidia-uvm").exists() {
        let _ = std::process::Command::new("nvidia-modprobe").args(["-c0", "-u"]).status();
    }
}

#[cfg(target_os = "linux")]
#[derive(Debug)]
struct Card {
    name: String,
    nodes: Vec<PathBuf>,
    /// The driver's id: its PCI domain, bus and device.
    id: u32,
}

/// The GPUs NVIDIA's driver runs and their device files; none is opened.
#[cfg(target_os = "linux")]
fn cards() -> Vec<Card> {
    let entries = std::fs::read_dir("/proc/driver/nvidia/gpus").into_iter().flatten().flatten();
    entries
        .filter_map(|entry| {
            let text = std::fs::read_to_string(entry.path().join("information")).ok()?;
            let (name, minor) = parse(&text)?;
            let mut nodes = vec![PathBuf::from(format!("/dev/nvidia{minor}"))];
            let drm = PathBuf::from("/sys/bus/pci/devices").join(entry.file_name()).join("drm");
            nodes.extend(std::fs::read_dir(drm).into_iter().flatten().flatten().map(|node| PathBuf::from("/dev/dri").join(node.file_name())));
            let id = card_list::id(entry.file_name().to_str()?)?;
            Some(Card { name, nodes, id })
        })
        .collect()
}

#[cfg(target_os = "linux")]
fn parse(information: &str) -> Option<(String, u32)> {
    let value = |key: &str| information.lines().find_map(|line| line.strip_prefix(key)).map(str::trim);
    Some((value("Model:")?.to_string(), value("Device Minor:")?.parse().ok()?))
}

/// The device files of every card but `chosen`. Empty unless exactly one card
/// has that name: two of the same model can't be told apart by it.
#[cfg(target_os = "linux")]
fn others(chosen: &str, cards: &[Card]) -> Vec<PathBuf> {
    if cards.iter().filter(|card| card.name == chosen).count() != 1 {
        return Vec::new();
    }
    cards.iter().filter(|card| card.name != chosen).flat_map(|card| card.nodes.clone()).collect()
}

/// Leaves the refused GPUs out of the driver's list of GPUs.
///
/// Works around a fault in NVIDIA's driver since version 570 (still in
/// 620.85.02): NVENC and NVDEC always open the listed GPU with the lowest
/// UUID, and fail if they may not, whichever GPU they are used on. See
/// <https://github.com/NVIDIA/nvidia-container-toolkit/issues/1249>. This part
/// can go once a driver has it fixed.
#[cfg(target_os = "linux")]
mod card_list {
    use std::cell::RefCell;
    use std::ffi::{c_int, c_ulong, c_void};

    thread_local! {
        /// The driver's ids of the GPUs that libraries on this thread don't see.
        static HIDDEN: RefCell<Vec<u32>> = const { RefCell::new(Vec::new()) };
    }

    pub fn hide(ids: Vec<u32>) {
        HIDDEN.set(ids);
    }

    /// The driver's id of the GPU at a PCI address (dddd:bb:dd.f).
    pub fn id(pci_address: &str) -> Option<u32> {
        let mut parts = pci_address.split([':', '.']).map(|part| u32::from_str_radix(part, 16).ok());
        let (domain, bus, device) = (parts.next()??, parts.next()??, parts.next()??);
        Some((domain & 0xffff) << 16 | bus << 8 | device)
    }

    // The layouts are those of NVIDIA's open-gpu-kernel-modules.
    #[repr(C)]
    pub struct Control {
        pub client: u32,
        pub object: u32,
        pub command: u32,
        pub flags: u32,
        pub parameters: *mut u32,
        pub size: u32,
        pub status: u32,
    }

    #[repr(C)]
    pub struct Wrapped {
        pub request: u32,
        pub size: u32,
        pub argument: *mut Control,
    }

    pub const CONTROL: u32 = 0x2a;
    pub const WRAPPED: u32 = 0xd3;
    const ATTACHED: u32 = 0x201;
    const PROBED: u32 = 0x214;
    const SLOTS: usize = 32;
    const END: u32 = u32::MAX;

    /// The number of an ioctl of type 'F', and the size of its argument.
    pub const fn request(number: u32, size: usize) -> c_ulong {
        (3 << 30 | (size as c_ulong) << 16) | (b'F' as c_ulong) << 8 | number as c_ulong
    }

    /// Stands in for the C library's ioctl(), for the libraries Meteor loads
    /// too. Only the list of GPUs is changed, and only in `run`.
    // Not in the tests' program: they call `shorten`.
    #[cfg(not(test))]
    #[unsafe(no_mangle)]
    unsafe extern "C" fn ioctl(fd: c_int, request: c_ulong, argument: *mut c_void) -> c_int {
        // SAFETY: the caller's own request, passed on as it is.
        let result = unsafe { libc::syscall(libc::SYS_ioctl, fd, request, argument) } as c_int;
        if result >= 0 {
            // SAFETY: the driver answered it, so the argument is what the request says.
            unsafe { shorten(request, argument) };
        }
        result
    }

    /// Shortens the answer to a successful ioctl, if it is a list of GPUs.
    ///
    /// # Safety
    /// `argument` must be what an ioctl `request` takes.
    pub unsafe fn shorten(asked: c_ulong, argument: *mut c_void) {
        const DIRECT: c_ulong = request(CONTROL, size_of::<Control>());
        const INDIRECT: c_ulong = request(WRAPPED, size_of::<Wrapped>());
        if asked != DIRECT && asked != INDIRECT || argument.is_null() {
            return;
        }
        // Gone while a thread ends, and then nothing is hidden.
        let _ = HIDDEN.try_with(|hidden| {
            let hidden = hidden.borrow();
            if hidden.is_empty() {
                return;
            }
            // SAFETY: as the function's; the sizes are checked before the lists are used.
            unsafe {
                let mut call = argument.cast::<Control>();
                if asked == INDIRECT {
                    let outer = &*argument.cast::<Wrapped>();
                    if outer.request != CONTROL || outer.size as usize != size_of::<Control>() {
                        return;
                    }
                    call = outer.argument;
                }
                if call.is_null() || (*call).status != 0 || (*call).parameters.is_null() {
                    return;
                }
                // Both start with the ids; the second has the excluded GPUs and each id's flags after them.
                let parts = match ((*call).command, (*call).size as usize) {
                    (ATTACHED, 128) => 1,
                    (PROBED, 384) => 3,
                    _ => return,
                };
                let list = std::slice::from_raw_parts_mut((*call).parameters, parts * SLOTS);
                let (ids, rest) = list.split_at_mut(SLOTS);
                let count = ids.iter().position(|id| *id == END).unwrap_or(SLOTS);
                let mut kept = 0;
                for i in 0..count {
                    if !hidden.contains(&ids[i]) {
                        ids[kept] = ids[i];
                        if parts == 3 {
                            rest[SLOTS + kept] = rest[SLOTS + i];
                        }
                        kept += 1;
                    }
                }
                ids[kept..count].fill(END);
                if parts == 3 {
                    rest[SLOTS + kept..SLOTS + count].fill(0);
                }
            }
        });
    }
}

#[cfg(target_os = "linux")]
mod landlock {
    use std::io;
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    use std::os::unix::fs::OpenOptionsExt;
    use std::path::{Path, PathBuf};

    /// LANDLOCK_ACCESS_FS_WRITE_FILE and _READ_FILE: opening a file to write or read.
    const OPEN: u64 = 1 << 1 | 1 << 2;
    const RULE_PATH_BENEATH: libc::c_int = 1;

    #[repr(C, packed)]
    struct PathBeneath {
        allowed: u64,
        parent: i32,
    }

    /// Refuses the calling thread, and threads it starts, to open `denied`.
    /// Landlock only knows what is allowed, so that's everything next to
    /// them, up to the root.
    pub fn refuse(denied: &[PathBuf]) -> io::Result<()> {
        let handled = OPEN;
        // SAFETY: the kernel reads 8 bytes, the first version of its struct.
        let ruleset = unsafe { libc::syscall(libc::SYS_landlock_create_ruleset, &handled as *const u64, size_of::<u64>(), 0) };
        if ruleset < 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: a new descriptor that nothing else owns.
        let ruleset = unsafe { OwnedFd::from_raw_fd(ruleset as i32) };
        allow_beside(&ruleset, Path::new("/"), denied)?;
        // SAFETY: both calls take plain values and change only this thread.
        unsafe {
            if libc::prctl(libc::PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0
                || libc::syscall(libc::SYS_landlock_restrict_self, ruleset.as_raw_fd(), 0) != 0
            {
                return Err(io::Error::last_os_error());
            }
        }
        Ok(())
    }

    fn allow_beside(ruleset: &OwnedFd, dir: &Path, denied: &[PathBuf]) -> io::Result<()> {
        for entry in std::fs::read_dir(dir)?.flatten() {
            let path = entry.path();
            // A link gives no access itself; its target is allowed where it is.
            if denied.contains(&path) || entry.file_type().is_ok_and(|t| t.is_symlink()) {
                continue;
            }
            if denied.iter().any(|d| d.starts_with(&path)) {
                allow_beside(ruleset, &path, denied)?;
                continue;
            }
            // One that has gone, or that this user can't reach, needs no rule.
            let Ok(file) = std::fs::OpenOptions::new().read(true).custom_flags(libc::O_PATH).open(&path) else { continue };
            let rule = PathBeneath { allowed: OPEN, parent: file.as_raw_fd() };
            // SAFETY: a filled-in rule of the kernel's layout, and open descriptors.
            if unsafe { libc::syscall(libc::SYS_landlock_add_rule, ruleset.as_raw_fd(), RULE_PATH_BENEATH, &rule as *const PathBeneath, 0) } != 0 {
                return Err(io::Error::last_os_error());
            }
        }
        Ok(())
    }
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;

    fn card(name: &str, minor: u32) -> Card {
        Card { name: name.into(), nodes: vec![format!("/dev/nvidia{minor}").into(), format!("/dev/dri/renderD{}", 129 + minor).into()], id: 0 }
    }

    #[test]
    fn only_the_cards_not_chosen_are_refused() {
        let cards = [card("NVIDIA GeForce RTX 4060 Ti", 0), card("NVIDIA GeForce RTX 3060", 1)];
        assert_eq!(others("NVIDIA GeForce RTX 3060", &cards), vec![PathBuf::from("/dev/nvidia0"), "/dev/dri/renderD129".into()]);
        assert!(others("Intel(R) UHD Graphics 770 (ADL-S GT1)", &cards).is_empty());
        assert!(others("NVIDIA GeForce RTX 3060", &cards[1..]).is_empty(), "nothing else to refuse");
        let twins = [card("NVIDIA GeForce RTX 3060", 0), card("NVIDIA GeForce RTX 3060", 1)];
        assert!(others("NVIDIA GeForce RTX 3060", &twins).is_empty(), "the name doesn't say which");
    }

    #[test]
    fn reads_a_card_from_proc() {
        let text = "Model: \t\t NVIDIA GeForce RTX 3060\nIRQ:   \t\t 172\nBus Location: \t 0000:09:00.0\nDevice Minor: \t 1\n";
        assert_eq!(parse(text), Some(("NVIDIA GeForce RTX 3060".into(), 1)));
        assert_eq!(parse("Model: x\n"), None);
    }

    #[test]
    fn leaves_the_refused_cards_out_of_the_list() {
        use super::card_list::*;
        const END: u32 = u32::MAX;
        let (first, second) = (id("0000:01:00.0").unwrap(), id("0000:09:00.0").unwrap());
        assert_eq!((first, second, id("0002:41:00.0")), (0x100, 0x900, Some(0x24100)));
        // Runs one answered request; the start of its list and of its flags.
        let ask = |command, size, wrapped: bool, status| {
            let mut list = [END; 96];
            list[..2].copy_from_slice(&[first, second]);
            list[64..].fill(0);
            list[64..66].copy_from_slice(&[7, 8]);
            let mut call = Control { client: 0, object: 0, command, flags: 0, parameters: list.as_mut_ptr(), size, status };
            let mut outer = Wrapped { request: CONTROL, size: size_of::<Control>() as u32, argument: &mut call };
            // SAFETY: arguments of the kinds the requests take.
            unsafe {
                if wrapped {
                    shorten(request(WRAPPED, size_of::<Wrapped>()), (&raw mut outer).cast());
                } else {
                    shorten(request(CONTROL, size_of::<Control>()), (&raw mut call).cast());
                }
            }
            [list[0], list[1], list[64], list[65]]
        };
        let whole = [first, second, 7, 8];
        assert_eq!(ask(0x201, 128, false, 0), whole, "nothing is hidden outside the fence");
        hide(vec![first]);
        assert_eq!(ask(0x201, 128, false, 0), [second, END, 7, 8]);
        assert_eq!(ask(0x201, 128, true, 0), [second, END, 7, 8]);
        assert_eq!(ask(0x214, 384, false, 0), [second, END, 8, 0]);
        assert_eq!(ask(0x202, 128, false, 0), whole, "another request");
        assert_eq!(ask(0x201, 64, false, 0), whole, "an unknown layout");
        assert_eq!(ask(0x201, 128, false, 1), whole, "a failed request");
        hide(Vec::new());
    }

    #[test]
    fn refuses_one_thread_and_its_children_only() {
        let opens = |path: &str| std::fs::OpenOptions::new().read(true).write(true).open(path).is_ok();
        let refused = std::thread::spawn(move || {
            if let Err(err) = landlock::refuse(&["/dev/zero".into()]) {
                eprintln!("no Landlock here: {err}");
                return None;
            }
            let child = std::thread::spawn(move || opens("/dev/zero")).join().unwrap();
            Some((opens("/dev/zero"), child, opens("/dev/null")))
        });
        if let Some(result) = refused.join().unwrap() {
            assert_eq!(result, (false, false, true));
        }
        assert!(opens("/dev/zero"), "the other threads keep it");
    }
}
