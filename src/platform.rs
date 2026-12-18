#[derive(Debug, Clone, Copy, Default)]
pub struct SafeAreaInsets {
    pub top: f32,
    pub bottom: f32,
    pub left: f32,
    pub right: f32,
}

#[cfg(target_os = "android")]
mod imp {
    use super::SafeAreaInsets;
    use jni::objects::JObject;
    use jni::JavaVM;
    use std::path::PathBuf;
    use std::sync::{Mutex, OnceLock};

    struct AndroidBridge {
        vm: JavaVM,
        activity: jni::objects::GlobalRef,
        data_dir: PathBuf,
    }

    static BRIDGE: OnceLock<AndroidBridge> = OnceLock::new();
    static INSETS: Mutex<SafeAreaInsets> = Mutex::new(SafeAreaInsets {
        top: 0.0,
        bottom: 0.0,
        left: 0.0,
        right: 0.0,
    });

    pub fn init_android(vm: JavaVM, activity: JObject, data_dir: String) {
        if let Ok(global) = vm.get_env().and_then(|e| e.new_global_ref(activity)) {
            let _ = BRIDGE.set(AndroidBridge {
                vm,
                activity: global,
                data_dir: PathBuf::from(data_dir),
            });
        }
    }

    pub fn set_safe_area(insets: SafeAreaInsets) {
        if let Ok(mut g) = INSETS.lock() {
            *g = insets;
        }
    }

    pub fn safe_area() -> SafeAreaInsets {
        INSETS.lock().map(|g| *g).unwrap_or_default()
    }

    pub fn app_data_dir() -> PathBuf {
        BRIDGE
            .get()
            .map(|b| b.data_dir.clone())
            .unwrap_or_else(|| PathBuf::from("/data/local/tmp/arrow_escape"))
    }

    fn call_void(method: &str) {
        let Some(b) = BRIDGE.get() else { return };
        if let Ok(mut env) = b.vm.attach_current_thread() {
            let _ = env.call_method(b.activity.as_obj(), method, "()V", &[]);
        }
    }

    fn call_bool(method: &str, arg: bool) {
        let Some(b) = BRIDGE.get() else { return };
        if let Ok(mut env) = b.vm.attach_current_thread() {
            let _ = env.call_method(
                b.activity.as_obj(),
                method,
                "(Z)V",
                &[jni::objects::JValue::Bool(if arg { 1 } else { 0 })],
            );
        }
    }

    pub fn play_click() {
        call_void("nativePlayClick");
    }

    pub fn play_exit() {
        call_void("nativePlayExit");
    }

    pub fn play_wrong() {
        call_void("nativePlayWrong");
    }

    pub fn play_win() {
        call_void("nativePlayWin");
    }

    pub fn play_lose() {
        call_void("nativePlayLose");
    }

    pub fn set_music_enabled(enabled: bool) {
        call_bool("nativeSetMusic", enabled);
    }

    pub fn vibrate_light() {
        call_void("nativeVibrateLight");
    }

    pub fn vibrate_medium() {
        call_void("nativeVibrateMedium");
    }
}

#[cfg(not(target_os = "android"))]
mod imp {
    use super::SafeAreaInsets;
    use std::path::PathBuf;

    pub fn safe_area() -> SafeAreaInsets {
        SafeAreaInsets::default()
    }

    pub fn app_data_dir() -> PathBuf {
        if let Ok(home) = std::env::var("HOME") {
            PathBuf::from(home).join(".local/share/arrow_escape")
        } else {
            PathBuf::from("./save_data")
        }
    }

    pub fn play_click() {}
    pub fn play_exit() {}
    pub fn play_wrong() {}
    pub fn play_win() {}
    pub fn play_lose() {}
    pub fn set_music_enabled(_enabled: bool) {}
    pub fn vibrate_light() {}
    pub fn vibrate_medium() {}
}

pub use imp::*;
