//! `release_idle_gpus`: gives the NVIDIA GPUs back once nothing streams.
//!
//! CUDA and NVIDIA's EGL keep a GPU's device files open until the process
//! exits, in Meteor as in its host. So after a stream that used one, and once
//! nothing would be interrupted, Meteor restarts, and its host with it.

use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use crate::depth::Depth;
use crate::host::{State, Supervisor};
use crate::proxy::Stats;

const POLL: Duration = Duration::from_secs(2);
/// For a separate host, which can't be asked whether its session is over.
const IDLE: Duration = Duration::from_secs(10);
/// For the built-in host, once it has no session. A headset that changes its
/// screens ends the session and starts the next one half a second later.
const IDLE_ASKED: Duration = Duration::from_secs(3);
/// Without video for this long, the built-in host is asked. A stream can
/// pause that long without being over, and the proxy waits 30 s to be sure.
const QUIET_MS: u64 = 1000;
/// The built-in host takes about 2 s to start.
const HOST_START: Duration = Duration::from_secs(10);

/// Set for the process an idle restart starts.
const RESTARTED: &str = "METEOR_IDLE_RESTART";
static RESTARTING: AtomicBool = AtomicBool::new(false);

/// Marks a restart's new process with why it was started.
pub fn mark(command: &mut std::process::Command) {
    if RESTARTING.load(Ordering::Relaxed) {
        command.env(RESTARTED, "1");
    } else {
        command.env_remove(RESTARTED);
    }
}

/// An idle restart started this process.
pub fn restarted() -> bool {
    std::env::var_os(RESTARTED).is_some()
}

/// How much longer the host may still be starting after an idle restart: a
/// headset that reconnects just then should wait for it, not be refused.
pub fn host_start_left() -> Duration {
    static SINCE: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();
    let since = SINCE.get_or_init(Instant::now);
    if restarted() { HOST_START.saturating_sub(since.elapsed()) } else { Duration::ZERO }
}

/// Decides when to restart.
#[derive(Default)]
struct Watch {
    /// Something may have opened a GPU since Meteor started. Without this a
    /// host that opens one at startup would be restarted forever.
    used: bool,
    idle_since: Option<Instant>,
}

impl Watch {
    /// Whether nothing has been `active` or `busy` for `wait`. `held` and
    /// `busy` are only asked when the answer matters.
    fn restart_now(&mut self, now: Instant, wait: Duration, active: bool, used: bool, held: impl FnOnce() -> bool, busy: impl FnOnce() -> bool) -> bool {
        self.used |= active || used;
        if active || !self.used {
            self.idle_since = None;
            return false;
        }
        if !held() {
            // Nothing to give back: wait for the next stream.
            self.used = false;
            self.idle_since = None;
            return false;
        }
        if busy() {
            self.idle_since = None;
            return false;
        }
        now.duration_since(*self.idle_since.get_or_insert(now)) >= wait
    }
}

pub fn start(stats: Arc<Stats>, depth: Option<Arc<Depth>>, host: Option<(Arc<Supervisor>, State)>) {
    host_start_left(); // counts from here
    let spawned = std::thread::Builder::new().name("gpu-idle".into()).spawn(move || {
        let mut watch = Watch::default();
        loop {
            std::thread::sleep(POLL);
            let asks = host.as_ref().is_some_and(|(host, _)| host.pid().is_some());
            let quiet = crate::proxy::now_ms().saturating_sub(stats.last_video_ms.load(Ordering::Relaxed)) >= QUIET_MS;
            let streaming = !(asks && quiet) && stats.video_clients.lock().map_or(true, |clients| !clients.is_empty());
            let active = streaming
                || crate::xr_control::CONNECTED.load(Ordering::Relaxed)
                || depth.as_ref().is_some_and(|d| d.working())
                || crate::depth_window::is_open()
                || crate::setup_window::is_open();
            let used = depth.as_ref().is_some_and(|d| d.opened_gpu());
            let held = || holds_nvidia(Path::new("/proc/self/fd")) || host.as_ref().and_then(|(h, _)| h.pid()).is_some_and(|pid| holds_nvidia(Path::new(&format!("/proc/{pid}/fd"))));
            let busy = || host.as_ref().is_some_and(|(host, state)| host.pid().is_some() && !host_is_free(host.instance.base, state));
            if watch.restart_now(Instant::now(), if asks { IDLE_ASKED } else { IDLE }, active, used, held, busy) {
                log::info!("Nothing streams any more: restarting to release the NVIDIA GPU (release_idle_gpus)");
                RESTARTING.store(true, Ordering::Relaxed);
                crate::restart();
                return;
            }
        }
    });
    if let Err(err) = spawned {
        log::warn!("Idle GPUs won't be released: {err}");
    }
}

fn holds_nvidia(fds: &Path) -> bool {
    std::fs::read_dir(fds).into_iter().flatten().flatten().any(|fd| std::fs::read_link(fd.path()).is_ok_and(|file| is_nvidia(&file)))
}

fn is_nvidia(file: &Path) -> bool {
    file.to_string_lossy().starts_with("/dev/nvidia")
}

/// Whether the host has no session, not even a paused one. No answer counts
/// as a session.
fn host_is_free(base: u16, state: &State) -> bool {
    match crate::host::session_status(base, state) {
        Ok(status) => is_free(&status),
        Err(err) => {
            log::debug!("Host session status: {err}");
            false
        }
    }
}

fn is_free(status: &serde_json::Value) -> bool {
    status["activeSessions"] == 0 && status["appRunning"] == false
}

#[cfg(test)]
mod tests {
    use super::*;

    fn no() -> bool {
        false
    }
    fn yes() -> bool {
        true
    }

    #[test]
    fn restarts_once_a_stream_has_been_over_for_a_while() {
        let start = Instant::now();
        let mut watch = Watch::default();
        assert!(!watch.restart_now(start, IDLE, true, false, yes, no), "streaming");
        assert!(!watch.restart_now(start + POLL, IDLE, false, false, yes, no), "only just ended");
        assert!(!watch.restart_now(start + POLL + IDLE / 2, IDLE, true, false, yes, no), "reconnected");
        let over = start + POLL + IDLE;
        assert!(!watch.restart_now(over, IDLE, false, false, yes, no));
        assert!(watch.restart_now(over + IDLE, IDLE, false, false, yes, no));
    }

    #[test]
    fn never_restarts_before_the_first_use() {
        let start = Instant::now();
        let mut watch = Watch::default();
        for i in 0..100 {
            assert!(!watch.restart_now(start + IDLE * i, IDLE, false, false, yes, no));
        }
    }

    #[test]
    fn a_session_the_host_still_has_puts_it_off() {
        let start = Instant::now();
        let mut watch = Watch::default();
        watch.restart_now(start, IDLE, true, false, yes, no);
        watch.restart_now(start, IDLE, false, false, yes, no);
        assert!(!watch.restart_now(start + IDLE, IDLE, false, false, yes, yes), "paused");
        assert!(!watch.restart_now(start + IDLE + POLL, IDLE, false, false, yes, no), "only just ended");
        assert!(!watch.restart_now(start + IDLE * 2, IDLE, false, false, yes, no), "a full wait again");
        assert!(watch.restart_now(start + IDLE * 2 + POLL, IDLE, false, false, yes, no));
    }

    #[test]
    fn a_stream_that_used_no_nvidia_gpu_needs_no_restart() {
        let start = Instant::now();
        let mut watch = Watch::default();
        watch.restart_now(start, IDLE, true, false, no, no);
        for i in 0..10 {
            assert!(!watch.restart_now(start + IDLE * i, IDLE, false, false, no, no));
        }
    }

    #[test]
    fn only_a_clear_answer_from_the_host_counts_as_free() {
        use serde_json::json;
        assert!(is_free(&json!({"activeSessions": 0, "appRunning": false, "paused": false})));
        assert!(!is_free(&json!({"activeSessions": 0, "appRunning": true, "paused": true})));
        assert!(!is_free(&json!({"activeSessions": 1, "appRunning": true, "paused": false})));
        assert!(!is_free(&json!({"status": false})));
    }

    #[test]
    fn knows_nvidias_device_files() {
        for file in ["/dev/nvidia0", "/dev/nvidiactl", "/dev/nvidia-uvm"] {
            assert!(is_nvidia(Path::new(file)));
        }
        assert!(!is_nvidia(Path::new("/dev/dri/renderD128")));
    }
}
