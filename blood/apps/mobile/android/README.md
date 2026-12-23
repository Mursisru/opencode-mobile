# OpenCode Blood — 100% Native Android

**Zero Java/Kotlin, zero Gradle, zero CMake, zero `blood_jni.c`.**

- `AndroidManifest.xml` declares `android:hasCode="false"` and launches `android.app.NativeActivity` directly into `lib/arm64-v8a/libopencode_blood.so`.
- Shares 100% of the pure-Blood core (`../app/`) with iOS (state, V2 REST + SSE protocol, turn coalescing, `Resonance` needle-field simulation, model names/variants, preferences).
- Renders directly over `ANativeWindow` + Vulkan (`pkg/ui/android`), using `pkg/http` + `pkg/tls` (system CA roots) and NDK `ACameraManager` / `AInputEvent` / `ALooper`.
- Rare ART-only OS APIs (e.g. `AndroidKeyStore`, photo picker) use a minimal pure-Blood `pkg/jni` (`JNIEnv*` vtable) escape hatch — no `.c` files or Gradle required.
- Packaged directly with `aapt2` + `zipalign` + `apksigner` via `../scripts/build-android-apk.sh`.

## Upstream Blockers (dispatched to Manager)
- **`ANDROID-01`:** `--cdylib --target android-arm64` (`aarch64-linux-android`, API 28+, NDK clang + Bionic libc).
- **`ANDROID-02`:** `pkg/ui/android/` (`ANativeActivity` + `ALooper` + Vulkan `VK_KHR_android_surface` + text shaping + `ui.android.Surface<Msg>` + soft keyboard + `pkg/tls` `/system/etc/security/cacerts`).