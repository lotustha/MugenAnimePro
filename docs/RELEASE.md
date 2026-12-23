# Suraj Anime — release checklist

State on 2026-09-08: code, Firebase project, Firestore config, backend and the
signed bundle are done. Everything below needs the owner's Google accounts
(no API exists for these clicks).

## Before the first Play upload

1. **Firebase Authentication** — console → `suraj-anime-watch` → Authentication
   → *Get started* → enable **Google** (pick the support email) and
   **Email/Password**. Until this is done every sign-in fails with
   `CONFIGURATION_NOT_FOUND`; the app cannot get past the login screen.
2. **AdMob** — create the app *Suraj Anime (Android, com.surajanime.watch)*
   and three ad units (App Open not needed): **Interstitial**, **Rewarded**.
   Put the ids into Firestore `surajAnime/appConfig`:
   `noonAdmobAppID`, `noonAdmobInterstitialID`, `noonAdmobRewardID` (and the
   `noonML*` mirrors). Then replace the test app id in
   `android/app/src/main/AndroidManifest.xml` (`APPLICATION_ID`) and rebuild.
   Test ids are Google's published ones and serve test ads only.
3. **Play Console** — create the app, upload
   `D:/surajanime-releases/suraj-anime-1.0.0-1.aab` to internal testing first.
   Play App Signing will show a *new* SHA-1: add it to the Firebase Android app
   (Project settings → Your apps → Add fingerprint) or Google sign-in from the
   Play build will fail. The upload key's SHA-1 is already registered.
4. **Subscriptions** — create `suraj_vip_1m`, `suraj_vip_3m`, `suraj_vip_12m`
   (base plans monthly / quarterly / yearly). Grant
   `play-billing-verifier@noon-anime.iam.gserviceaccount.com` access to the
   Suraj app (Users and permissions → invite). The backend already verifies
   purchases against `com.surajanime.watch`.
5. **Listing** — privacy policy URL (the app's Settings still links NooN's
   `noonanime.com/privacy-policy`; change `lib/app/modules/settings/views/settings_view.dart`
   if Suraj gets its own), screenshots, content rating, data safety.

## Already done (for reference)

- Firebase project `suraj-anime-watch`, Android app
  `1:355494497847:android:dbe8c57bb10617698139b2`, `google-services.json`.
- Firestore (asia-south1) `surajAnime/appConfig` seeded; rules allow anonymous
  read of that document only.
- FCM: backend `fcm.php` sends every push to NooN's and Suraj's projects
  (`fcm-sender@suraj-anime-watch` service account on the VPS).
- Backend `/user/verifyPurchase` accepts `package: com.surajanime.watch`.
- Signing: `android/suraj-anime.jks` (alias `suraj-anime`; passwords in `android/key.properties`). Upload-key SHA-1 `1D:2A:B5:31:A6:70:57:C5:36:FA:86:9C:86:33:29:DB:6A:9F:39:45` must be added to the Firebase Android app for Google sign-in on locally built releases.

## Rebuild

```bash
export JAVA_HOME="/c/Program Files/Android/Android Studio/jbr"
flutter build appbundle --release
```

Bump `version:` in `pubspec.yaml` before each upload (Play rejects a reused
version code).
