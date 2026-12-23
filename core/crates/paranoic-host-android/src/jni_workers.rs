//! The isolated document-worker service (Kotlin `DocumentWorkers`), reached from Rust through JNI.
//! Only bounded bytes cross: no paths, grants or keys.

use crate::jni_keys::HOST;
use jni::objects::{JByteArray, JClass, JValue};
use jni::JNIEnv;
use paranoic_bridge::{DocumentWorkers, HostBytes, HostWorkerOpened};
use std::sync::Arc;

fn with_workers<T>(fallback: T, call: impl FnOnce(&mut JNIEnv, &JClass) -> Option<T>) -> T {
    let Some(host) = HOST.get() else { return fallback };
    let Some(class) = host.workers.as_ref() else { return fallback };
    let Ok(mut env) = host.vm.attach_current_thread_permanently() else { return fallback };
    let class: &JClass = class.as_obj().into();
    env.with_local_frame::<_, Option<T>, jni::errors::Error>(16, |env| {
        let result = call(env, class);
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return Ok(None);
        }
        Ok(result)
    }).ok().flatten().unwrap_or(fallback)
}

struct Workers;
impl DocumentWorkers for Workers {
    /// Kotlin returns the session id, or a negative error code (2 unsupported, 3 failed, 4 busy).
    fn start(&self, kind: u8) -> HostWorkerOpened {
        let failed = HostWorkerOpened { error: 3, id: 0 };
        with_workers(failed, |env, class| {
            let id = env.call_static_method(class, "start", "(I)J", &[JValue::Int(i32::from(kind))]).ok()?.j().ok()?;
            Some(if id > 0 { HostWorkerOpened { error: 0, id: id as u64 } } else { HostWorkerOpened { error: id.unsigned_abs().clamp(2, 4) as u32, id: 0 } })
        })
    }
    fn receive(&self, id: u64, size: u32) -> HostBytes {
        let failed = HostBytes { error: 3, data: Vec::new() };
        with_workers(failed, |env, class| {
            let value = env.call_static_method(class, "receive", "(JI)[B", &[JValue::Long(id as i64), JValue::Int(size as i32)]).ok()?;
            let object = value.l().ok()?;
            if object.is_null() { return Some(HostBytes { error: 3, data: Vec::new() }); }
            Some(HostBytes { error: 0, data: env.convert_byte_array(JByteArray::from(object)).ok()? })
        })
    }
    fn send(&self, id: u64, data: Vec<u8>) -> u32 {
        with_workers(3, |env, class| {
            let array = env.byte_array_from_slice(&data).ok()?;
            let code = env.call_static_method(class, "send", "(J[B)I", &[JValue::Long(id as i64), JValue::Object(&array)]).ok()?.i().ok()?;
            Some(code.clamp(0, 4) as u32)
        })
    }
    fn stop(&self, id: u64) {
        with_workers((), |env, class| { env.call_static_method(class, "stop", "(J)V", &[JValue::Long(id as i64)]).ok().map(|_| ()) })
    }
}

pub(crate) fn workers() -> Option<Arc<dyn DocumentWorkers>> {
    HOST.get().and_then(|h| h.workers.as_ref()).map(|_| Arc::new(Workers) as Arc<dyn DocumentWorkers>)
}
