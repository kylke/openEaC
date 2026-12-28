// SPDX-License-Identifier: Apache-2.0
//! The adapter on SIL Kit: a CAN controller on each bus, and a part in SIL
//! Kit's virtual time. SIL Kit calls the handlers below from its own thread:
//! all they do is send an event.

use std::ffi::{c_char, c_void, CStr, CString};
use std::path::Path;
use std::sync::mpsc::Sender;

use crate::api::{
    c_string, Api, CanFrame, CanFrameEvent, Clock, ClockHandlers, Handle, ParticipantConnection, ParticipantStatus,
};
use crate::api::{WatchHandlers, FLAG_EXTENDED, FLAG_FD, FLAG_REMOTE, FLAG_XL, STATE_ERROR, STATE_SHUTDOWN};
use crate::step::{Frame, MAX_LENGTH};
use crate::{Event, Received};

/// What a handler gets back from SIL Kit. Never freed: SIL Kit may call as
/// long as the program runs.
struct Context {
    events: Sender<Event>,
    /// The adapter's own name on SIL Kit.
    name: String,
    /// For a Frame: its bus, by its place in the manifest.
    bus: usize,
}

pub struct SilKit {
    api: Api,
    participant: Handle,
    controllers: Vec<Handle>,
    clock: Clock,
}

impl SilKit {
    /// Joins the registry under `name`, and the `buses` by their names on SIL
    /// Kit. The clock does not run before `start`.
    pub fn join(
        library: Option<&Path>,
        registry: &str,
        name: &str,
        buses: &[String],
        step_ns: u64,
        events: &Sender<Event>,
    ) -> Result<SilKit, String> {
        let api = Api::load(library)?;
        let participant = api.participant(&c_text(name)?, &c_text(registry)?)?;
        let context = |bus| -> *mut c_void {
            let context = Context { events: events.clone(), name: name.into(), bus };
            Box::into_raw(Box::new(context)).cast()
        };
        // SAFETY: the participant is alive, and the contexts are never freed.
        unsafe {
            let clock = api.clock(participant, step_ns, context(0), &CLOCK)?;
            let mut controllers = Vec::new();
            for (i, bus) in buses.iter().enumerate() {
                let controller = c_text(&format!("CAN{i}"))?;
                controllers.push(api.join(participant, &controller, &c_text(bus)?, context(i), on_frame)?);
            }
            api.watch(participant, context(0), &WATCH)?;
            Ok(SilKit { api, participant, controllers, clock })
        }
    }

    pub fn version(&self) -> &str {
        &self.api.version
    }

    /// Takes part in the run. The first step comes when all are there.
    pub fn start(&self) -> Result<(), String> {
        // SAFETY: the participant is alive as long as `self`; so below.
        unsafe { self.api.start(self.clock) }
    }

    pub fn send(&self, bus: usize, frame: &Frame) -> Result<(), String> {
        let frame = CanFrame::classic(frame.id, frame.extended, &frame.data);
        unsafe { self.api.send(self.controllers[bus], &frame) }
    }

    pub fn complete_step(&self) -> Result<(), String> {
        unsafe { self.api.complete_step(self.clock) }
    }

    /// Stops the run for all that take part. An error when it does not run.
    pub fn stop(&self, reason: &CStr) -> Result<(), String> {
        unsafe { self.api.stop(self.clock, reason) }
    }
}

impl Drop for SilKit {
    fn drop(&mut self) {
        // SAFETY: destroyed once, and not used after it.
        let _ = unsafe { self.api.destroy(self.participant) };
    }
}

fn c_text(text: &str) -> Result<CString, String> {
    CString::new(text).map_err(|_| format!("{text:?} holds a NUL character"))
}

const CLOCK: ClockHandlers = ClockHandlers { step: on_step, stopping: on_end, shut_down: on_end, aborted: on_aborted };
const WATCH: WatchHandlers = WatchHandlers { joined: on_joined, left: on_left, status: on_status, system: on_system };

/// # Safety
/// `context` is one that `join` made; so for the handlers.
unsafe fn tell(context: *mut c_void, event: Event) {
    let _ = (*context.cast::<Context>()).events.send(event);
}

unsafe extern "C" fn on_step(context: *mut c_void, _time_sync: Handle, now_ns: u64, duration_ns: u64) {
    tell(context, Event::Step { now_ns, duration_ns });
}

unsafe extern "C" fn on_end(context: *mut c_void, _lifecycle: Handle) {
    tell(context, Event::Stopping);
}

unsafe extern "C" fn on_aborted(context: *mut c_void, _lifecycle: Handle, _last_state: i16) {
    tell(context, Event::Broken(Some("SIL Kit aborted the run".into())));
}

unsafe extern "C" fn on_frame(context: *mut c_void, _controller: Handle, event: *const CanFrameEvent) {
    let bus = (*context.cast::<Context>()).bus;
    let frame = &*(*event).frame;
    let data = match frame.data.data.is_null() {
        true => &[],
        false => std::slice::from_raw_parts(frame.data.data, frame.data.size),
    };
    let extended = frame.flags & FLAG_EXTENDED != 0;
    let last_id = if extended { 0x1FFF_FFFF } else { 0x7FF };
    if frame.flags & (FLAG_REMOTE | FLAG_FD | FLAG_XL) != 0 || data.len() > MAX_LENGTH || frame.id > last_id {
        return tell(context, Event::NotClassic(frame.id));
    }
    let frame = Frame { id: frame.id, extended, data: data.to_vec() };
    // one sent before the run has a time before 0
    let time_ns = u64::try_from((*event).timestamp as i64).unwrap_or(0);
    tell(context, Event::Frame(Received { time_ns, bus, frame }));
}

unsafe extern "C" fn on_joined(context: *mut c_void, _monitor: Handle, who: *const ParticipantConnection) {
    tell(context, Event::Joined(c_string((*who).name)));
}

unsafe extern "C" fn on_left(context: *mut c_void, _monitor: Handle, who: *const ParticipantConnection) {
    tell(context, Event::Left(c_string((*who).name)));
}

/// A program that starts and stops with the others changed its state.
unsafe extern "C" fn on_status(
    context: *mut c_void,
    _monitor: Handle,
    who: *const c_char,
    status: *const ParticipantStatus,
) {
    let (who, reason) = (c_string(who), c_string((*status).reason));
    let own = who == (*context.cast::<Context>()).name;
    match (*status).state {
        STATE_SHUTDOWN if own => tell(context, Event::ShutDown),
        STATE_ERROR if own => {
            tell(context, Event::Broken(Some(format!("SIL Kit reports an error of {who}: {reason}"))))
        }
        STATE_ERROR => tell(context, Event::Lost(format!("{who} was lost or reported an error ({reason})"))),
        _ => {}
    }
}

unsafe extern "C" fn on_system(context: *mut c_void, _monitor: Handle, state: i16) {
    if state == STATE_ERROR {
        tell(context, Event::Broken(None));
    }
}
