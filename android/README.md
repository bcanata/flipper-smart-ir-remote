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

On a phone with an IR blaster, `./gradlew installDebug installDebugAndroidTest` followed by
`adb shell am instrument -w dev.canata.smartir.test/dev.canata.smartir.IrProbe` measures how long a
pattern the driver accepts. Some drivers refuse more than about 200 ms at once, so the app splits
long signals at their frame gaps.

With a Flipper on the *Phone link* screen (already allowed once in the app) and the phone's top edge
5-10 cm from its IR window, add `-e test loop` (and `-e aim 5` for a carrier sweep): the phone
transmits, the Flipper decodes, and the results come back over Bluetooth.
