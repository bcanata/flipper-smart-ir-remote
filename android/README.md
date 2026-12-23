# Smart IR for Android

Native Android client (Kotlin, Jetpack Compose) for Smart IR Remote. Android 8.0 or later.

- **This phone**: sends with the phone's own IR blaster (`ConsumerIrManager`), no Flipper needed.
- **Flipper**: sends over Bluetooth LE through the Flipper app's *Phone link*
  ([protocol](../docs/PROTOCOL.md)). Works on phones without an IR blaster.

Reading a remote and saving `.ir` files always go through the Flipper: Android has no public API
for receiving infrared.

The code database is the CC0 set shared with the iPhone app
(`apple/SmartIRApp/Databases`), added to the assets at build time.

## Build

Needs JDK 17+ and the Android SDK (platform 36); set `ANDROID_HOME`.

```bash
./gradlew assembleDebug testDebugUnitTest
```

The encoder tests compare every bundled code with timings produced by the Flipper firmware's own C
encoders. `tools/ir_referans/uret.sh` regenerates that reference file.
