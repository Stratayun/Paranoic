//! Android native media index and hardware thumbnails (`AndroidMediaBridge`), reached directly
//! from Rust through JNI in batched binary calls (zero Dart round-trips).
//! Only ordinary shared-storage files ever cross this boundary; vaults and the safe stay isolated.

use crate::jni_keys::HOST;
use jni::objects::{JByteArray, JClass, JValue};
use jni::JNIEnv;
use paranoic_bridge::{PlatformMedia, SystemFolderUsage, SystemMediaItem, SystemMediaStats};
use std::sync::Arc;

fn with_media<T>(call: impl FnOnce(&mut JNIEnv, &JClass) -> Option<T>) -> Option<T> {
    let host = HOST.get()?;
    let class = host.media.as_ref()?;
    let mut env = host.vm.attach_current_thread_permanently().ok()?;
    let class: &JClass = class.as_obj().into();
    env.with_local_frame::<_, Option<T>, jni::errors::Error>(16, |env| {
        let result = call(env, class);
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return Ok(None);
        }
        Ok(result)
    }).ok().flatten()
}

struct Cursor<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Cursor<'a> {
    fn new(buf: &'a [u8]) -> Self { Self { buf, pos: 0 } }
    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        let end = self.pos.checked_add(n)?;
        let slice = self.buf.get(self.pos..end)?;
        self.pos = end;
        Some(slice)
    }
    fn u8(&mut self) -> Option<u8> { Some(self.take(1)?[0]) }
    fn u16(&mut self) -> Option<u16> {
        let b = self.take(2)?;
        Some(u16::from_le_bytes([b[0], b[1]]))
    }
    fn u32(&mut self) -> Option<u32> {
        let b = self.take(4)?;
        Some(u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
    }
    fn u64(&mut self) -> Option<u64> {
        let b = self.take(8)?;
        Some(u64::from_le_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
    }
    fn string(&mut self) -> Option<String> {
        let len = usize::from(self.u16()?);
        let bytes = self.take(len)?;
        std::str::from_utf8(bytes).ok().map(str::to_owned)
    }
}

fn decode_media_items(bytes: &[u8]) -> Option<Vec<SystemMediaItem>> {
    let mut c = Cursor::new(bytes);
    let count = usize::try_from(c.u32()?).ok()?.min(100_000);
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        let path = c.string()?;
        let bytes = c.u64()?;
        let modified_ms = c.u64()?;
        let duration_ms = c.u64()?;
        let kind = c.u8()?;
        out.push(SystemMediaItem { path, bytes, modified_ms, duration_ms, kind });
    }
    Some(out)
}

fn decode_media_stats(bytes: &[u8]) -> Option<SystemMediaStats> {
    let mut c = Cursor::new(bytes);
    let mut stats = SystemMediaStats::default();
    for slot in &mut stats.kind_bytes { *slot = c.u64()?; }
    for slot in &mut stats.kind_counts { *slot = c.u64()?; }
    stats.downloads = c.u64()?;
    for day in &mut stats.week { *day = c.u32()?; }
    let folder_count = usize::from(c.u16()?).min(64);
    stats.folders = Vec::with_capacity(folder_count);
    for _ in 0..folder_count {
        let folder = c.string()?;
        let bytes = c.u64()?;
        stats.folders.push(SystemFolderUsage { folder, bytes });
    }
    Some(stats)
}

struct AndroidMedia;

impl PlatformMedia for AndroidMedia {
    fn query_media(&self, root_prefix: &str, limit: u32) -> Option<Vec<SystemMediaItem>> {
        let raw = with_media(|env, class| {
            let root = env.new_string(root_prefix).ok()?;
            let value = env.call_static_method(
                class,
                "queryMediaPacked",
                "(Ljava/lang/String;I)[B",
                &[JValue::Object(&root), JValue::Int(limit.min(100_000) as i32)],
            ).ok()?;
            let obj = value.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        })?;
        decode_media_items(&raw)
    }

    fn thumbnail(&self, local_path: &str, side: u32) -> Option<Vec<u8>> {
        with_media(|env, class| {
            let path = env.new_string(local_path).ok()?;
            let value = env.call_static_method(
                class,
                "thumbnail",
                "(Ljava/lang/String;I)[B",
                &[JValue::Object(&path), JValue::Int(side.clamp(32, 1024) as i32)],
            ).ok()?;
            let obj = value.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        })
    }

    fn video_frame(&self, local_path: &str, side: u32) -> Option<Vec<u8>> {
        with_media(|env, class| {
            let path = env.new_string(local_path).ok()?;
            let value = env.call_static_method(
                class,
                "videoFrame",
                "(Ljava/lang/String;I)[B",
                &[JValue::Object(&path), JValue::Int(side.clamp(32, 1024) as i32)],
            ).ok()?;
            let obj = value.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        })
    }

    fn media_stats(&self, root_prefix: &str) -> Option<SystemMediaStats> {
        let raw = with_media(|env, class| {
            let root = env.new_string(root_prefix).ok()?;
            let value = env.call_static_method(
                class,
                "mediaStatsPacked",
                "(Ljava/lang/String;)[B",
                &[JValue::Object(&root)],
            ).ok()?;
            let obj = value.l().ok()?;
            if obj.is_null() { return None; }
            env.convert_byte_array(JByteArray::from(obj)).ok()
        })?;
        decode_media_stats(&raw)
    }
}

pub(crate) fn media() -> Option<Arc<dyn PlatformMedia>> {
    HOST.get().and_then(|h| h.media.as_ref()).map(|_| Arc::new(AndroidMedia) as Arc<dyn PlatformMedia>)
}
