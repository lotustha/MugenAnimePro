# Built-in Kotlin / AGP 9 migration — attempted 2026-08-18, blocked upstream

## Why we tried

Release builds warn:

> Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP):
> async_wallpaper, firebase_analytics, in_app_review, package_info_plus,
> wakelock_plus, webview_flutter_android.
> Future versions of Flutter will fail to build if your app uses plugins that
> apply KGP.

Nothing breaks today. This is Flutter warning about a future release.

## What the migration actually requires

Built-in Kotlin needs **Flutter 3.47+ AND AGP 9.0+** — the app-side Gradle edits
alone do nothing. Flutter 3.47's own template still ships
`android.builtInKotlin=false`, so it is opt-in and only works once *no* plugin
applies KGP.

Target toolchain, taken from a `flutter create` project on 3.47 (not guessed):

| | Was | Target |
|---|---|---|
| Flutter | 3.44.4 | 3.47.0 |
| Gradle | 8.14 | 9.3.1 |
| AGP | 8.11.1 | 9.1.0 |
| Kotlin | 2.2.20 | 2.4.0 |

App-side edits: drop `id("kotlin-android")` and the `android { kotlinOptions }`
block, add a top-level `kotlin { compilerOptions { jvmTarget = JVM_17 } }`, and
remove `android.enableJetifier` (Jetifier no longer exists in AGP 9).

## Why it is blocked

`flutter_inappwebview_android` 1.1.3 — the video player, i.e. the core of this
app — fails to even evaluate under AGP 9:

```
Build file '...flutter_inappwebview_android-1.1.3/android/build.gradle' line: 44
> `getDefaultProguardFile('proguard-android.txt')` is no longer supported since
  it includes `-dontoptimize` ... Instead use 'proguard-android-optimize.txt'
```

Upstream **has** fixed this on `master` (it now calls the `-optimize` variant),
but the fix is in **no published release**. The newest stable is 1.1.3, published
**October 2024**; only `1.2.0-beta.x` exists beyond it.

We are not shipping this app's video player from an unreleased git ref or a beta.
That is the whole product.

## Why the app-side edits were reverted too, not kept

Removing `kotlin-android` is only valid *with* AGP 9's built-in Kotlin. Under
AGP 8 there is no built-in Kotlin, so an app module without KGP cannot compile
its own Kotlin (`MainActivity.kt`). The toolchain bump and the app-side edits are
one atomic change; neither half stands alone.

## What was kept

- **Flutter 3.47.0** (the SDK upgrade itself is fine on AGP 8.11.1).
- `in_app_review` 2.0.10 → 2.0.12, `async_wallpaper` 3.1.0 → 3.2.0.
- Analyzer excludes for the platform folders, added by the 3.47 migrator.

## When to retry

Watch for a **stable** `flutter_inappwebview` release whose
`flutter_inappwebview_android/android/build.gradle` uses
`proguard-android-optimize.txt`. Then redo the table above and rebuild.

Remaining KGP holders to re-check at that point. Note `webview_flutter_android`
is transitive via **google_mobile_ads**, and `package_info_plus` is transitive
too — neither is upgradable on its own:

| Plugin | Direct? |
|---|---|
| async_wallpaper | yes (least maintained; prime suspect) |
| firebase_analytics | yes (pinned back by other constraints) |
| in_app_review | yes |
| wakelock_plus | yes (pinned back) |
| webview_flutter_android | no — via google_mobile_ads |
| package_info_plus | no |

## Runtime testing this needs when it does happen

A green build proves nothing here. `android.enableR8.fullMode=false` exists
because R8's aggressive mode breaks Pigeon channel registration — failures show
up at runtime as "Unable to establish connection on channel
dev.flutter.pigeon.*". Before shipping an AGP 9 build, exercise on a real device:
Google sign-in, Firestore reads, FCM, an AdMob ad, the webview player, and
wallpaper set/download. Also re-check `kotlin.incremental=false`, which is set
because Kotlin's incremental compiler crashes when the pub cache (`C:`) and the
project (`D:`) sit on different drives.
