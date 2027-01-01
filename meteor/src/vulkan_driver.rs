//! Which Vulkan driver to open for an explicitly selected GPU.
//!
//! The Vulkan loader opens every installed driver, and NVIDIA's keeps the
//! device files of all its GPUs open for as long as the instance lives. That
//! stops another program from taking such a GPU, for example a virtual
//! machine with PCI passthrough. So once the user has picked an Intel or AMD
//! GPU for depth, ncnn gets that vendor's driver alone. Without a choice, or
//! with an NVIDIA one, the loader opens every driver as before.

use std::path::{Path, PathBuf};

/// A user who sets one of these has already chosen the drivers.
const OVERRIDES: [&str; 5] =
    ["VK_DRIVER_FILES", "VK_ICD_FILENAMES", "VK_LOADER_DRIVERS_SELECT", "VK_LOADER_DRIVERS_DISABLE", "NCNN_VULKAN_DRIVER"];

const NVIDIA: &str = "0x10de";

/// The PCI vendor of a Vulkan device name, and what its drivers' files are called.
fn vendor(gpu: &str) -> Option<(&'static str, &'static [&'static str])> {
    let gpu = gpu.to_ascii_lowercase();
    if gpu.contains("nvidia") {
        None
    } else if gpu.contains("intel") {
        Some(("0x8086", &["intel"]))
    } else if gpu.contains("amd") || gpu.contains("radeon") {
        Some(("0x1002", &["radeon", "amdvlk", "amd_icd"]))
    } else {
        None
    }
}

/// The drivers to try, one at a time, for `gpu`; None to open all of them.
pub fn only_for(gpu: Option<&str>) -> Option<Vec<PathBuf>> {
    if !cfg!(target_os = "linux") || OVERRIDES.iter().any(|name| std::env::var_os(name).is_some_and(|v| !v.is_empty())) {
        return None;
    }
    select(gpu?, &manifest_dirs(), Path::new("/sys/class/drm"))
}

fn select(gpu: &str, manifests: &[PathBuf], drm: &Path) -> Option<Vec<PathBuf>> {
    let (id, names) = vendor(gpu)?;
    let vendors = drm_vendors(drm);
    // Only NVIDIA's GPUs can still be offered in the menu while their driver
    // is closed (nvidia_gpus), so a third vendor's keep the loader.
    if !vendors.iter().any(|v| v == NVIDIA) || vendors.iter().any(|v| v != NVIDIA && v != id) {
        return None;
    }
    let found = drivers(manifests, names);
    (!found.is_empty()).then_some(found)
}

fn manifest_dirs() -> Vec<PathBuf> {
    let mut roots: Vec<PathBuf> = ["/etc", "/usr/local/share", "/usr/share"].iter().map(PathBuf::from).collect();
    if let Some(dirs) = std::env::var_os("XDG_DATA_DIRS") {
        for dir in std::env::split_paths(&dirs).filter(|d| d.is_absolute()) {
            if !roots.contains(&dir) {
                roots.push(dir);
            }
        }
    }
    roots.into_iter().map(|root| root.join("vulkan/icd.d")).collect()
}

/// The PCI vendors of the PC's GPUs, read without opening one.
fn drm_vendors(drm: &Path) -> Vec<String> {
    let mut found = Vec::new();
    for entry in std::fs::read_dir(drm).into_iter().flatten().flatten() {
        if !entry.file_name().to_string_lossy().starts_with("renderD") {
            continue;
        }
        if let Ok(vendor) = std::fs::read_to_string(entry.path().join("device/vendor")) {
            found.push(vendor.trim().to_string());
        }
    }
    found
}

fn drivers(manifests: &[PathBuf], names: &[&str]) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = Vec::new();
    for dir in manifests {
        let mut files: Vec<PathBuf> = std::fs::read_dir(dir).into_iter().flatten().flatten().map(|e| e.path()).collect();
        files.sort();
        for file in files {
            let name = file.file_name().unwrap_or_default().to_string_lossy().to_ascii_lowercase();
            if !name.ends_with(".json") || !names.iter().any(|n| name.contains(n)) {
                continue;
            }
            if let Some(library) = std::fs::read_to_string(&file).ok().and_then(|text| library(&text, dir))
                && !found.contains(&library)
            {
                found.push(library);
            }
        }
    }
    // Intel's driver for old GPUs, after the one for current GPUs.
    found.sort_by_key(|path| path.to_string_lossy().contains("hasvk"));
    found
}

/// `library_path`: a path, one relative to the manifest, or a bare name for
/// the system's library path.
fn library(manifest: &str, dir: &Path) -> Option<PathBuf> {
    let json: serde_json::Value = serde_json::from_str(manifest).ok()?;
    let path = PathBuf::from(json.get("ICD")?.get("library_path")?.as_str()?);
    Some(if path.is_relative() && path.components().count() > 1 { dir.join(path) } else { path })
}

/// The names of the GPUs NVIDIA's driver runs, from /proc: no device is opened.
pub fn nvidia_gpus() -> Vec<String> {
    nvidia_gpus_in(Path::new("/proc/driver/nvidia/gpus"))
}

fn nvidia_gpus_in(root: &Path) -> Vec<String> {
    let mut found: Vec<String> = std::fs::read_dir(root)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|entry| std::fs::read_to_string(entry.path().join("information")).ok())
        .filter_map(|text| text.lines().find_map(|line| line.strip_prefix("Model:").map(|model| model.trim().to_string())))
        .filter(|model| !model.is_empty())
        .collect();
    found.sort();
    found.dedup();
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    const INTEL: &str = "Intel(R) UHD Graphics 770 (ADL-S GT1)";

    struct Pc(PathBuf);
    impl Pc {
        fn new(name: &str, vendors: &[&str]) -> Pc {
            let root = std::env::temp_dir().join(format!("meteor-vulkan-driver-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&root);
            for (i, vendor) in vendors.iter().enumerate() {
                let device = root.join(format!("drm/renderD{}/device", 128 + i));
                std::fs::create_dir_all(&device).unwrap();
                std::fs::write(device.join("vendor"), format!("{vendor}\n")).unwrap();
            }
            std::fs::create_dir_all(root.join("icd.d")).unwrap();
            let pc = Pc(root);
            pc.manifest("intel_hasvk_icd.json", "/usr/lib/libvulkan_intel_hasvk.so");
            pc.manifest("intel_icd.json", "/usr/lib/libvulkan_intel.so");
            pc.manifest("nvidia_icd.json", "libGLX_nvidia.so.0");
            pc.manifest("radeon_icd.json", "../lib/libvulkan_radeon.so");
            pc
        }
        fn manifest(&self, name: &str, library: &str) {
            let text = format!(r#"{{"file_format_version":"1.0.0","ICD":{{"library_path":"{library}","api_version":"1.4.0"}}}}"#);
            std::fs::write(self.0.join("icd.d").join(name), text).unwrap();
        }
        fn select(&self, gpu: &str) -> Option<Vec<PathBuf>> {
            select(gpu, &[self.0.join("icd.d")], &self.0.join("drm"))
        }
    }
    impl Drop for Pc {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn a_selected_intel_gpu_opens_only_intels_driver() {
        let pc = Pc::new("intel", &["0x8086", NVIDIA, NVIDIA]);
        assert_eq!(
            pc.select(INTEL),
            Some(vec!["/usr/lib/libvulkan_intel.so".into(), "/usr/lib/libvulkan_intel_hasvk.so".into()])
        );
    }

    #[test]
    fn a_selected_amd_gpu_opens_only_amds_driver() {
        let pc = Pc::new("amd", &["0x1002", NVIDIA]);
        assert_eq!(pc.select("AMD Radeon RX 480 Graphics (RADV POLARIS10)"), Some(vec![pc.0.join("icd.d/../lib/libvulkan_radeon.so")]));
    }

    #[test]
    fn an_nvidia_or_unknown_choice_keeps_the_loader() {
        let pc = Pc::new("nvidia", &["0x8086", NVIDIA]);
        assert_eq!(pc.select("NVIDIA GeForce RTX 3060"), None);
        assert_eq!(pc.select("llvmpipe (LLVM 21)"), None);
        assert_eq!(only_for(None), None);
    }

    #[test]
    fn pcs_whose_other_gpus_would_leave_the_menu_keep_the_loader() {
        assert_eq!(Pc::new("alone", &["0x8086"]).select(INTEL), None);
        assert_eq!(Pc::new("three", &["0x8086", "0x1002", NVIDIA]).select(INTEL), None);
    }

    #[test]
    fn nvidia_gpu_names_come_from_proc() {
        let pc = Pc::new("proc", &[]);
        for (address, model) in [("0000:01:00.0", "NVIDIA GeForce RTX 4060 Ti"), ("0000:09:00.0", "NVIDIA GeForce RTX 3060")] {
            let dir = pc.0.join("gpus").join(address);
            std::fs::create_dir_all(&dir).unwrap();
            std::fs::write(dir.join("information"), format!("Model: \t\t {model}\nIRQ:   \t\t 172\nGPU UUID: \t GPU-0\n")).unwrap();
        }
        assert_eq!(nvidia_gpus_in(&pc.0.join("gpus")), ["NVIDIA GeForce RTX 3060", "NVIDIA GeForce RTX 4060 Ti"]);
        assert!(nvidia_gpus_in(&pc.0.join("missing")).is_empty());
    }
}
