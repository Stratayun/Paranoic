use jni::objects::{GlobalRef, JByteArray, JClass, JValue};
use jni::sys::{jint, JNI_VERSION_1_6};
use jni::{JNIEnv, JavaVM};
use paranoic_app::{LockBinder, PlatformKeys};
use paranoic_bridge::{HostBytes, RecordSealer};
use std::ffi::c_void;
use std::sync::{Arc, OnceLock};

/// The VM and the Kotlin classes, kept from `JNI_OnLoad`: threads started by Rust or Dart cannot find app
/// classes by name, so the classes are resolved once on the loading thread.
pub(crate) struct AndroidHostClasses {
    pub(crate) vm: JavaVM,
    pub(crate) keys: GlobalRef,
    pub(crate) workers: Option<GlobalRef>,
    pub(crate) media: Option<GlobalRef>,
    pub(crate) saf: Option<GlobalRef>,
}
pub(crate) static HOST: OnceLock<AndroidHostClasses> = OnceLock::new();

const CLASS: &str = "io/github/stratayun/paranoic/platform/RustKeys";
const WORKERS: &str = "io/github/stratayun/paranoic/platform/DocumentWorkers";
const MEDIA: &str = "io/github/stratayun/paranoic/platform/AndroidMediaBridge";
const SAF: &str = "io/github/stratayun/paranoic/platform/SafBridge";

fn resolve_optional(env: &mut JNIEnv, name: &str) -> Option<GlobalRef> {
    match env.find_class(name) {
        Ok(class) => env.new_global_ref(class).ok(),
        Err(_) => { let _ = env.exception_clear(); None }
    }
}

/// Called by Android when Kotlin loads the library (`System.loadLibrary("paranoic_ffi")`).
#[allow(unsafe_code)]
// SAFETY: the symbol name is the one the JVM looks up; the function only stores the VM and class references.
#[unsafe(no_mangle)]
pub extern "system" fn JNI_OnLoad(vm: JavaVM, _reserved: *mut c_void) -> jint {
    let Ok(mut env) = vm.get_env() else { return JNI_VERSION_1_6 };
    let Ok(class) = env.find_class(CLASS) else { let _ = env.exception_clear(); return JNI_VERSION_1_6 };
    let Ok(keys) = env.new_global_ref(class) else { return JNI_VERSION_1_6 };
    let workers = resolve_optional(&mut env, WORKERS);
    let media = resolve_optional(&mut env, MEDIA);
    let saf = resolve_optional(&mut env, SAF);
    let _ = HOST.set(AndroidHostClasses { vm, keys, workers, media, saf });
    JNI_VERSION_1_6
}

fn with_env<T>(fallback: T, call: impl FnOnce(&mut JNIEnv, &JClass) -> Option<T>) -> T {
    let Some(host) = HOST.get() else { return fallback };
    let Ok(mut env) = host.vm.attach_current_thread_permanently() else { return fallback };
    let class: &JClass = host.keys.as_obj().into();
    env.with_local_frame::<_, Option<T>, jni::errors::Error>(16, |env| {
        let result = call(env, class);
        if env.exception_check().unwrap_or(false) {
            let _ = env.exception_clear();
            return Ok(None);
        }
        Ok(result)
    }).ok().flatten().unwrap_or(fallback)
}

fn zero_java_byte_array(env: &mut JNIEnv, array: &JByteArray) {
    if let Ok(len) = env.get_array_length(array) {
        if len > 0 {
            let zeros = vec![0i8; len as usize];
            let _ = env.set_byte_array_region(array, 0, &zeros);
        }
    }
}

fn bytes_call(method: &str, slot: jint, data: Vec<u8>) -> HostBytes {
    let failed = HostBytes { error: 3, data: Vec::new() };
    let mut input = zeroize::Zeroizing::new(data);
    with_env(failed, |env, class| {
        let array = env.byte_array_from_slice(&input).ok()?;
        input.iter_mut().for_each(|b| *b = 0);
        let call_res = env.call_static_method(class, method, "(I[B)[B", &[JValue::Int(slot), JValue::Object(&array)]);
        zero_java_byte_array(env, &array);
        let value = call_res.ok()?;
        let object = value.l().ok()?;
        if object.is_null() { return Some(HostBytes { error: 1, data: Vec::new() }); }
        let out_array = JByteArray::from(object);
        let converted = env.convert_byte_array(&out_array);
        zero_java_byte_array(env, &out_array);
        let out = converted.ok()?;
        Some(HostBytes { error: 0, data: out })
    })
}

fn int_call(method: &str, slot: jint, fallback: jint) -> jint {
    with_env(fallback, |env, class| env.call_static_method(class, method, "(I)I", &[JValue::Int(slot)]).ok()?.i().ok())
}

struct Sealer;
impl RecordSealer for Sealer {
    fn available(&self) -> bool { HOST.get().is_some() }
    fn seal(&self, data: Vec<u8>) -> HostBytes { bytes_call("seal", 0, data) }
    fn open(&self, data: Vec<u8>) -> HostBytes { bytes_call("open", 0, data) }
    fn established(&self) -> bool { int_call("established", 0, 0) == 1 }
}

struct AndroidLockBinder;
impl LockBinder for AndroidLockBinder {
    fn available(&self) -> bool { HOST.get().is_some() }
    fn mix(&self, input: &[u8], create: bool) -> Option<[u8; 32]> {
        with_env(None, |env, class| {
            let array = env.byte_array_from_slice(input).ok()?;
            let call_res = env.call_static_method(
                class,
                "lockMix",
                "([BZ)[B",
                &[JValue::Object(&array), JValue::Bool(u8::from(create))],
            );
            zero_java_byte_array(env, &array);
            let value = call_res.ok()?;
            let object = value.l().ok()?;
            if object.is_null() { return None; }
            let out_array = JByteArray::from(object);
            let converted = env.convert_byte_array(&out_array);
            zero_java_byte_array(env, &out_array);
            let bytes = zeroize::Zeroizing::new(converted.ok()?);
            let out: [u8; 32] = bytes.as_slice().try_into().ok()?;
            Some(Some(out))
        })
    }
    fn erase(&self) {
        let _ = with_env(1, |env, class| env.call_static_method(class, "lockErase", "()I", &[]).ok()?.i().ok());
    }
}

struct AndroidVaultBinder;
impl paranoic_app::VaultDeviceBinder for AndroidVaultBinder {
    fn available(&self) -> bool {
        with_env(0, |env, class| {
            env.call_static_method(class, "vaultBindHardwareAvailable", "()I", &[]).ok()?.i().ok()
        }) == 1
    }
    fn derive_secret(&self, vault_id: &[u8; 16], create: bool) -> Option<[u8; 32]> {
        const DOMAIN: &[u8] = b"paranoic/vault/device-bind/v1";
        let mut input = Vec::with_capacity(DOMAIN.len() + vault_id.len());
        input.extend_from_slice(DOMAIN);
        input.extend_from_slice(vault_id);
        with_env(None, |env, class| {
            let array = env.byte_array_from_slice(&input).ok()?;
            let call_res = env.call_static_method(
                class,
                "vaultBindMix",
                "([BZ)[B",
                &[JValue::Object(&array), JValue::Bool(u8::from(create))],
            );
            zero_java_byte_array(env, &array);
            let value = call_res.ok()?;
            let object = value.l().ok()?;
            if object.is_null() { return None; }
            let out_array = JByteArray::from(object);
            let converted = env.convert_byte_array(&out_array);
            zero_java_byte_array(env, &out_array);
            let bytes = zeroize::Zeroizing::new(converted.ok()?);
            let out: [u8; 32] = bytes.as_slice().try_into().ok()?;
            Some(Some(out))
        })
    }
}

struct AndroidAnchorTrust;
impl paranoic_app::AnchorTrust for AndroidAnchorTrust {
    fn established(&self) -> paranoic_core::Result<bool> {
        let rc = with_env(-1, |env, class| {
            env.call_static_method(class, "anchorEstablished", "()I", &[]).ok()?.i().ok()
        });
        match rc {
            1 => Ok(true),
            0 => Ok(false),
            _ => Err(paranoic_core::CoreError::new(
                paranoic_core::ErrorCode::Io,
                "keystore anchor trust state unavailable",
            )),
        }
    }
    fn mark_established(&self) -> paranoic_core::Result<()> {
        let rc = with_env(-1, |env, class| {
            env.call_static_method(class, "markAnchorEstablished", "()I", &[]).ok()?.i().ok()
        });
        if rc == 1 {
            Ok(())
        } else {
            Err(paranoic_core::CoreError::new(
                paranoic_core::ErrorCode::Io,
                "failed to record keystore anchor trust state",
            ))
        }
    }
}

pub(crate) fn keys() -> PlatformKeys {
    if HOST.get().is_none() { return PlatformKeys::default(); }
    PlatformKeys {
        sealer: Some(Arc::new(Sealer)),
        lock_binder: Some(Arc::new(AndroidLockBinder)),
        vault_binder: Some(Arc::new(AndroidVaultBinder)),
        anchor_trust: Some(Arc::new(AndroidAnchorTrust)),
        document_workers: crate::jni_workers::workers(),
        media: crate::jni_media::media(),
        saf: crate::jni_saf::saf(),
    }
}

/// JNI handoff for biometric slot KEK: Kotlin retrieves the one-shot 32-byte KEK
/// prepared by Rust without Dart ever seeing raw KEK bytes.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_stratayun_paranoic_platform_RustKeys_bioTakeKek<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    token: jni::objects::JString<'local>,
) -> jni::sys::jbyteArray {
    let Ok(token_str) = env.get_string(&token) else { return std::ptr::null_mut(); };
    let Some(kek) = paranoic_bridge::bio_handoff::take_bio_kek(&token_str.to_string_lossy()) else {
        return std::ptr::null_mut();
    };
    match env.byte_array_from_slice(kek.as_ref()) {
        Ok(arr) => arr.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// JNI handoff: discard an unused prepared KEK token when the user cancels BiometricPrompt.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_stratayun_paranoic_platform_RustKeys_bioDiscardKek<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    token: jni::objects::JString<'local>,
) {
    if let Ok(token_str) = env.get_string(&token) {
        paranoic_bridge::bio_handoff::discard_bio_kek(&token_str.to_string_lossy());
    }
}

/// JNI handoff: Kotlin stashes an unsealed 32-byte slot KEK directly into Rust's process-local
/// `Zeroizing` handoff map, immediately zeroes the Java `byte[]`, and gets back an opaque UUID token.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_stratayun_paranoic_platform_RustKeys_bioStashKek<'local>(
    mut env: JNIEnv<'local>,
    _class: JClass<'local>,
    secret: JByteArray<'local>,
) -> jni::sys::jstring {
    let converted = env.convert_byte_array(&secret);
    zero_java_byte_array(&mut env, &secret);
    let Ok(raw) = converted else { return std::ptr::null_mut(); };
    let raw = zeroize::Zeroizing::new(raw);
    if raw.len() != 32 {
        return std::ptr::null_mut();
    }
    let mut kek = zeroize::Zeroizing::new([0u8; 32]);
    kek.copy_from_slice(&raw);
    let Some(token) = paranoic_bridge::bio_handoff::stash_bio_kek(kek) else {
        return std::ptr::null_mut();
    };
    match env.new_string(token) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// JNI handoff: Kotlin stashes a one-shot app-lock biometric confirmation token in Rust
/// immediately after `RustKeys.authorize(prepared, cipher)` succeeds, so Dart cannot unlock the app
/// without native hardware-backed biometric verification.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_stratayun_paranoic_platform_RustKeys_bioStashAppLockToken<'local>(
    env: JNIEnv<'local>,
    _class: JClass<'local>,
) -> jni::sys::jstring {
    let Some(token) = paranoic_bridge::bio_handoff::stash_app_lock_token() else {
        return std::ptr::null_mut();
    };
    match env.new_string(token) {
        Ok(s) => s.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

/// Direct Android -> Rust emergency Quick Lock entry point: wipes biometric KEK handoffs
/// and runs `App::lock_all()` synchronously, returning 1 when confirmed by Rust, 0 if core was not
/// started yet (nothing open in Rust), or -1 on error.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_stratayun_paranoic_platform_RustKeys_emergencyLockAll<'local>(
    _env: JNIEnv<'local>,
    _class: JClass<'local>,
) -> jint {
    paranoic_bridge::bio_handoff::clear_all_bio_keks();
    crate::invoke_emergency_lock()
}
