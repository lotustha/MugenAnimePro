# Kiro foundation and entry screens — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app is called Kiro, every screen takes the Kiro colours, type and buttons from the shared tokens, the Kiro sun mark is the logo and launcher icon, and splash, onboarding, sign-in and create-account are rebuilt to the Stitch export.

**Architecture:** Values change in the places the last restyle centralised (`AppColors`, `ui_tokens.dart`, the kit buttons, `theme.dart`); call sites keep their token names. One `kAppName` constant carries the name. One `KiroMark` painter carries the logo, and a script draws the same geometry into the launcher and splash PNGs. The four entry screens are rewritten as views over the existing controllers; no controller behaviour changes except a full-page create-account in place of the bottom sheet.

**Tech Stack:** Flutter, GetX, existing packages only. `flutter_launcher_icons` and `flutter_native_splash` (already dev dependencies) regenerate the Android resources. Python 3 with Pillow draws the PNGs.

**Spec:** `docs/superpowers/specs/2026-12-06-kiro-design.md`. Design source: `docs/design/kiro-stitch/<screen>/code.html` and `docs/design/kiro-stitch/kiro_design_system.md`.

**Scope:** This is plan 1 of 2. It covers the spec's sections *The design system, as tokens*, *The name*, *The logo* and *Rebuilt screens*. The spec's *The other screens* (25 screens in four batches) gets its own plan once this one has landed, because which screens still differ from the export is only visible after the tokens change.

## Global Constraints

- Worktree `D:\surajanime-home`, branch `feat/kiro-design`. Never touch `D:\surajanime`.
- Never change: application id `com.surajanime.watch`, Dart package name `suraj_anime`, Firebase project, Firestore document `surajAnime/appConfig`, FCM topics, `MugenApiService.appSlug` (`suraj-anime`), GetStorage keys, keystore, `kPlayStoreUrl`, any identifier, file name, class name or import path that contains "suraj".
- Colours (exact): background `#1D1D1F`, surface `#262629`, surfaceElevated `#303034`, border `#3A3A3E`, text `#F5F5F7`, textMuted `#AAAAAA`, textFaint `#8E8E93`, accent `#007AFF`, accent dark `#0062CC`, accent soft `#007AFF` at 12%, gold `#FFC107`.
- Primary action: fill `#F5F5F7`, label `#1D1D1F`. Secondary action: fill `#F5F5F7` at 12%, label `#F5F5F7`. Buttons and pills are stadium-shaped. Inputs and cards radius 12, posters 6, sheet top 16.
- The accent is only for the logo, progress and scrubbers, the selected nav marker, unread dots, links in running text, and focus. Never a button fill, never a large fill.
- No gradient text, glow, blur or heavy shadow.
- Copy is sentence case and exactly as the export has it: `Welcome back`, `Continue with Google`, `or`, `Email`, `Password`, `Forgot password?`, `Sign in`, `New here?`, `Create an account`, `Create account`, `Name`, `Already have an account?`, `Skip`, `Next`, `Get started`.
- No new features, no new packages, no new downloaded images.
- GetX module layout; never edit `lib/generated/locales.g.dart`; never import from `lib_refrence/`.
- One Flutter, Dart or Gradle command at a time (8 GB machine). While iterating run only the focused test file. Before every commit run the suite in two halves, then analyze:
  ```bash
  cd /d/surajanime-home
  flutter test --no-pub --concurrency=1 $(ls test/*.dart | head -n 56)
  flutter test --no-pub --concurrency=1 $(ls test/*.dart | tail -n +57) test/manga test/content
  flutter analyze 2>&1 | grep -E "^ *(info|warning|error) " | wc -l
  ```
  Re-count the split when files are added. The analyze count must stay at or below **67**.
- A release build must run without `--no-pub`. Before every commit: `git checkout -- linux macos windows`. Stage by path, never `git add -A`.
- A test that pins a value this plan changes on purpose is updated, not deleted.
- Commit messages end with a blank line and `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

1. **Light fills with light text.** A widget that put white text or a white spinner on what used to be a red or white fill is now off-white on off-white. The theme's `onPrimary` must be dark and the kit's loading spinner dark on a primary button. Test in Task 1.
2. **Accent as a fill.** Call sites that used `AppColors.brand` / `primaryRed` / `hiAnime` as a button or chip background now paint blue blocks, against the design. Task 2 lists every `backgroundColor`/`color:` fill that resolves to the accent and moves buttons to the kit.
3. **Sign-in failure paths.** Empty fields, a second tap while signing in, a failed Google sign-in: one request, the button comes back from its loading state, the existing error notice still shows. Tests in Task 7.
4. **Small screen, large text, keyboard up.** Sign-in and create-account at 360 × 640 with text scale 1.3 and a 300 px keyboard inset scroll and do not overflow. Tests in Task 7.
5. **The old name left where a user reads it.** Semantics labels, share texts, the gallery album caption, the rating prompt, notification text. Task 3 ends with a search whose only allowed hits are identifiers.

---

### Task 1: Kiro tokens — colours, type, buttons, theme

**Files:**
- Modify: `lib/theme/app_color.dart`, `lib/widget/ui/ui_tokens.dart`, `lib/widget/ui/app_buttons.dart`, `lib/theme/theme.dart`, `pubspec.yaml` (`flutter_native_splash` colours)
- Test: create `test/kiro_tokens_test.dart`; update `test/ui_kit_test.dart` and any test that pins `Colors.white` / `Colors.black` on a kit button

**Interfaces — Produces:**
- `AppColors` keeps every existing name with the values in Global Constraints; `partyAccent` = `brand`; `hiAnimeSecondary` = `Color(0xFF9CC7FF)`; `hiAnimeTetradic` = `Color(0xFFCFE3FF)`; `onPrimary`, `onSecondary`, `onTertiary` aliases stay as they are (they are text on accent or on dark tints).
- New in `AppColors`: `static const Color action = Color(0xFFF5F5F7);` (primary button fill), `static const Color onAction = Color(0xFF1D1D1F);`, `static const Color actionSoft = Color(0x1FF5F5F7);` (secondary button fill).
- `ui_tokens.dart`: `kPageTitleStyle` 24/32 Poppins 600; `kSectionTitleStyle` 20/28 Poppins 600; `kRowTitleStyle` 16/22 Poppins 600; `kBodyStyle` 14/20 Mulish 400; `kCaptionStyle` 12/16 Mulish 400; new `kDisplayStyle` 28/36 Poppins 600, `kLabelLargeStyle` 15/20 Mulish 600, `kLabelStyle` 13/18 Mulish 600, `kLabelSmallStyle` 11/14 Mulish 600; new `const double kButtonRadius = 999; kCardRadius = 12; kPosterRadius = 6; kSheetRadius = 16;`. Existing styles not named here keep their size.
- `PrimaryButton` / `SecondaryButton`: same constructors; `StadiumBorder`; fills and labels from `AppColors.action` / `onAction` / `actionSoft` / `text`; spinner `onAction` on primary, `text` on secondary; height 48 (compact 36).
- `darkTheme`: `scaffoldBackgroundColor` background; `ColorScheme.dark(primary: AppColors.action, onPrimary: AppColors.onAction, secondary: AppColors.brand, surface: AppColors.surface, onSurface: AppColors.text, error: AppColors.danger)`; `progressIndicatorTheme.color` = `AppColors.brand`; `textSelectionTheme` cursor and handles `AppColors.brand`; `inputDecorationTheme`: filled `surface`, radius 12, border `border`, focused border `text`, hint `textFaint`; `bottomSheetTheme` background `surfaceElevated`, top radius 16; `dividerTheme` colour `border`.

- [ ] **Step 1: Failing tests** in `test/kiro_tokens_test.dart`:
  - `AppColors` values: the eleven hex values in Global Constraints, by name.
  - pump `PrimaryButton(label: 'Play', onPressed: () {})` in `darkTheme`: the `Material`/button background resolves to `Color(0xFFF5F5F7)`, the label colour to `Color(0xFF1D1D1F)`, the shape is a `StadiumBorder`, height 48.
  - `PrimaryButton(loading: true)`: the `CircularProgressIndicator` colour is `Color(0xFF1D1D1F)` (Review Focus 1).
  - `SecondaryButton`: background `Color(0x1FF5F5F7)`, label `Color(0xFFF5F5F7)`.
  - `darkTheme.colorScheme.primary == Color(0xFFF5F5F7)`, `onPrimary == Color(0xFF1D1D1F)` (Review Focus 1), `secondary == Color(0xFF007AFF)`; `darkTheme.progressIndicatorTheme.color == Color(0xFF007AFF)`; `scaffoldBackgroundColor == Color(0xFF1D1D1F)`.
  - a bare `FilledButton` under `darkTheme` paints `0xFFF5F5F7`, not blue (Review Focus 2).
  - `kPageTitleStyle.fontSize == 24`, `height * fontSize == 32`, `fontFamily == kDisplayFont`; `kLabelLargeStyle` 15 / weight 600 / Mulish.
- [ ] **Step 2:** `flutter test --no-pub test/kiro_tokens_test.dart` → FAIL on the values.
- [ ] **Step 3:** Implement. Update the doc comment at the top of `AppColors` to describe Kiro. Every `SystemUiOverlayStyle` the app sets (`grep -rn SystemUiOverlayStyle lib`) uses `AppColors.background` for the status and navigation bars with light icons, except over full-screen art or video. In `pubspec.yaml` set both `flutter_native_splash` colours to `"#1D1D1F"` (the resources are regenerated in Task 4).
- [ ] **Step 4:** Focused test PASS; update the tests that pinned the old button colours; full suite (two halves) + analyze ≤ 67.
- [ ] **Step 5:** Commit `style(kiro): charcoal surfaces, off-white actions and one blue accent`.

### Task 2: Sweep hard-coded colours and accent fills

**Files:**
- Modify: every file under `lib/` outside `lib/theme/` that `grep -rn "Color(0x\|Colors\.red\|Colors\.redAccent" lib --include=*.dart` lists, and every call site found in Step 1's second search
- Test: update the widget tests of the touched files; add cases to `test/kiro_tokens_test.dart` only where a shared widget changes

**Rules:**
- A literal that is chrome (a surface, a border, a text colour, a red accent) becomes the matching token. A literal that is content stays and gets a one-line comment saying why: the Google logo's four colours, pure black behind video, scrims and fades over art (`Colors.black` with alpha), the gold of a rating star (`AppColors.gold`).
- An accent used as a **fill** for a button or chip (`backgroundColor:` / `color:` resolving to `brand`, `primaryRed`, `primary`, `hiAnime`) becomes a kit `PrimaryButton` / `SecondaryButton`, or `AppColors.action` with `onAction` text when the widget cannot be swapped. An accent on progress, a selected marker, an unread dot, a link or a focus ring stays.
- `Colors.white` / `Colors.black` used as text or icon colour on a normal surface become `AppColors.text` / `AppColors.onAction`; on art or video they stay.
- Behaviour does not change. No layout changes in this task.

- [ ] **Step 1:** List the work: the grep above, and `grep -rn "backgroundColor: *AppColors\.\(brand\|primaryRed\|primary\|hiAnime\)\b\|color: *AppColors\.\(brand\|primaryRed\|primary\|hiAnime\)\b" lib --include=*.dart`. Record both counts in the ledger.
- [ ] **Step 2:** For each touched screen that has a widget test pinning a colour, change the expectation first and watch it fail; then change the code. A touched widget with no test gets one assertion on its resolved fill or text colour in its nearest existing test file.
- [ ] **Step 3:** Verify: the first grep lists only the commented content colours; the second lists only progress, markers, dots, links and focus. Record the remaining lines in the ledger with their reason.
- [ ] **Step 4:** Full suite (two halves) + analyze ≤ 67.
- [ ] **Step 5:** Commit `style(kiro): no hard-coded chrome colours, no accent-filled buttons`.

### Task 3: The name

**Files:**
- Create: `lib/app/utils/app_identity.dart`
- Modify: `android/app/src/main/AndroidManifest.xml` (`android:label="Kiro"`), `ios/Runner/Info.plist` (`CFBundleDisplayName` and `CFBundleName` → `Kiro`), `lib/main.dart` (`title:`), and every file `grep -rIl "Suraj" lib` lists that shows the name to a user
- Test: create `test/app_identity_test.dart`; update the nine test files `grep -rln "Suraj" test` lists

**Interfaces — Produces:** `const String kAppName = 'Kiro';` in `app_identity.dart`. Every user-visible string builds on it.

**Exact copy:** wordmark `Kiro`; `Kiro is loading` (splash semantics); `Kiro viewer` (default viewer name); `Cartoon on Kiro`; `Top 10 this week`; `Enjoying Kiro?`; `Saved to gallery. Look in the Kiro album.` with the album itself named `Kiro`; share texts `Shared from Kiro`, `Read it on Kiro`, `Read <title> on Kiro: <url>`, `Wallpaper from Kiro`; `This title isn’t available on Kiro.`; `Kiro — code <code>`.

- [ ] **Step 1: Failing tests:** `kAppName == 'Kiro'`; then in the existing tests change each pinned string to the copy above (Home header wordmark in `home_unified_view_test.dart` / `home_billboard_test.dart`, share texts in `news_detail_test.dart` and `manga_detail_test.dart`, the album caption and share text in `wallpaper_preview_test.dart` and `wallpaper_files_test.dart`, the splash label in `splash_view_test.dart`). Run them → FAIL.
- [ ] **Step 2:** Implement with `kAppName`. Leave every identifier in Global Constraints alone.
- [ ] **Step 3:** Verify (Review Focus 5): `grep -rIn "Suraj" lib android/app/src/main/AndroidManifest.xml ios/Runner/Info.plist | grep -v "suraj_anime\|surajanime\|surajAnime\|suraj-anime"` → no user-visible string; record any remaining line and why it is an identifier or a comment.
- [ ] **Step 4:** Full suite (two halves) + analyze ≤ 67.
- [ ] **Step 5:** Commit `feat(kiro): the app is called Kiro`.

### Task 4: The Kiro mark, launcher icon and native splash

**Files:**
- Create: `lib/widget/ui/kiro_mark.dart`, `tool/make_kiro_assets.py`, `assets/logo/kiro_icon.png`, `assets/logo/kiro_icon_foreground.png`, `assets/logo/kiro_splash.png`
- Modify: `pubspec.yaml` (`flutter_launcher_icons`, `flutter_native_splash` image paths and `#1D1D1F` backgrounds; assets list), `flutter_launcher_icons.yaml` (same image, or delete the file if `pubspec.yaml` is the one in use), the generated Android resources those tools write
- Delete: files in `assets/logo/` that nothing references after Tasks 5 to 7 (decide at the end of Task 7; `google.png` stays if sign-in uses it)
- Test: `test/kiro_mark_test.dart`

**Interfaces — Produces:**
- `class KiroMark extends StatelessWidget { const KiroMark({super.key, this.width = 88, this.semanticLabel = 'Kiro'}); }` — height is `width * 54 / 88`. Painted from the export's three shapes in an 88 × 54 box: sun `M16 44C16 28.536 28.536 16 44 16C59.464 16 72 28.536 72 44H16Z` in `AppColors.brand`; the K `M36 44V28H40.5V35.2L47.8 28H53.2L44.8 36L53.6 44H48.1L40.5 36.8V44H36Z` in `AppColors.background`; horizon `Rect(4, 45, 80 × 1.5)` radius 0.75 in `AppColors.text`.
- `class KiroWordmark extends StatelessWidget { const KiroWordmark({super.key, this.markWidth = 36, this.style}); }` — the mark, 8 px, then `kAppName` in `kRowTitleStyle` unless `style` is given.
- `tool/make_kiro_assets.py <out_dir>`: draws the same geometry with Pillow. `kiro_icon.png` 1024 × 1024, `#1D1D1F` background, mark 620 px wide, centred. `kiro_icon_foreground.png` 1024 × 1024 transparent, mark 440 px wide, centred (adaptive-icon safe zone). `kiro_splash.png` 512 × 512 transparent, mark 320 px wide.

- [ ] **Step 1: Failing tests** in `test/kiro_mark_test.dart`: `KiroMark(width: 88)` is 88 × 54 and `KiroMark(width: 36)` is 36 × 22.09 (± 0.1); its semantics label is `Kiro`; the painter paints three shapes in order with colours `0xFF007AFF`, `0xFF1D1D1F`, `0xFFF5F5F7` (`paints..path(color:)..path(color:)..rrect(color:)`); `KiroWordmark` shows a `KiroMark` and the text `Kiro`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement the widget; write and run the script (`python -I tool/make_kiro_assets.py assets/logo`); look at the three PNGs.
- [ ] **Step 4:** Point `flutter_launcher_icons` (image and adaptive foreground, adaptive background `#1D1D1F`) and `flutter_native_splash` (image `kiro_splash.png`, colour `#1D1D1F`, and the `android_12` block) at them. Run, one after the other: `dart run flutter_launcher_icons`, then `dart run flutter_native_splash:create`. Expected: both end without an error and `git status` shows changed files under `android/app/src/main/res/`.
- [ ] **Step 5:** Focused test PASS; full suite (two halves) + analyze ≤ 67.
- [ ] **Step 6:** Commit `feat(kiro): the rising-sun mark, launcher icon and native splash`.

### Task 5: Splash

**Files:**
- Modify: `lib/app/modules/splash/views/splash_view.dart`
- Test: `test/splash_view_test.dart`

**Design:** `docs/design/kiro-stitch/splash/code.html`. Centre: `KiroMark(width: 88)`, 16 px, `Kiro` in `kPageTitleStyle`. Bottom, 32 px above the safe area, inside the 16 px page margin: a 4 px line, track `AppColors.border`, fill `AppColors.brand`, full radius, sweeping (the existing sweep controller drives it). The existing entry animation moves and fades the mark in; `kSplashEntry` keeps its value. `SplashController` and the startup logic are not touched.

- [ ] **Step 1: Failing tests:** the stage shows one `KiroMark` 88 wide and the text `Kiro`; no `Image.asset('assets/logo/logo.png')`; the loading line is 4 high with track `0xFF3A3A3E` and fill `0xFF007AFF`; the semantics label is `Kiro is loading`; after `kSplashEntry` the mark's opacity is 1; with `MediaQuery.disableAnimations` the mark is shown at once and nothing ticks.
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** PASS; full suite + analyze.
- [ ] **Step 5:** Commit `feat(kiro): splash with the mark and a loading line`.

### Task 6: Onboarding

**Files:**
- Modify: `lib/app/modules/onboarding/views/onboarding_view.dart`, `lib/app/modules/onboarding/controllers/onboarding_controller.dart` (slide copy and image paths only; `Get.offNamed('/login')` and the storage flag stay)
- Test: create `test/onboarding_view_test.dart`

**Design:** `docs/design/kiro-stitch/onboarding/code.html`. Three slides. Art fills the top of the screen and fades to `AppColors.background` with a plain linear fade; below it a headline in `kDisplayStyle` and one line of body in `kBodyStyle` / `textMuted`; page dots (current `text`, others `border`); `Skip` top right as a text button in `kLabelStyle` / `textMuted`; a full-width `PrimaryButton` reading `Next`, and `Get started` on the last slide.

**Copy:** 1. `Anime in Sub, Dub & Hindi` / `Stream top series and films in the language you love.` 2. `Manga, news and wallpapers` / `Everything around your favourite shows, in one place.` 3. `Watch together` / `Start a watch party and react with friends in real time.`

**Art:** the three image paths the controller names today, if those files exist and are listed in `pubspec.yaml`; if they do not exist (the controller names `assets/images/anime1.png` to `anime3.png`), use existing bundled art and record the choice as a ruling. A slide whose image fails to load shows the background colour, never an error box.

- [ ] **Step 1: Failing tests:** slide 1 shows its headline and body and a `PrimaryButton` labelled `Next`; tapping `Next` twice reaches slide 3 whose button reads `Get started`; tapping it, and tapping `Skip` on slide 1, each call the controller's finish once (inject or spy the controller); three dots with the current one in `0xFFF5F5F7`; an image that fails to load leaves no `ErrorWidget`; at 360 × 640 and text scale 1.3 nothing overflows.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS; full suite + analyze.
- [ ] **Step 5:** Commit `feat(kiro): onboarding in three quiet slides`.

### Task 7: Sign in and Create account

**Files:**
- Modify: `lib/app/modules/login/views/login_view.dart` (rewritten), `lib/app/modules/login/controllers/login_controller.dart`, `lib/app/routes/app_routes.dart`, `lib/app/routes/app_pages.dart`
- Create: `lib/app/modules/login/views/create_account_view.dart`, `lib/widget/ui/app_text_field.dart`
- Delete: `lib/app/modules/login/views/signUpBottomSheet.dart`
- Test: create `test/login_view_test.dart`, `test/create_account_view_test.dart`, `test/login_controller_test.dart`

**Design:** `docs/design/kiro-stitch/sign_in/code.html` and `create_account/code.html`, top to bottom, 16 px margins, 24 px between groups:
- Sign in: `KiroWordmark`; `Welcome back` in `kPageTitleStyle`; a full-width stadium button, fill `surface`, 1 px `border`, the Google logo (`assets/logo/google.png`, 20 px) and `Continue with Google` in `kLabelLargeStyle`; a divider row `or`; `AppTextField` `Email` and `AppTextField` `Password` with a show/hide eye; `Forgot password?` right-aligned in `kLabelStyle` / `textMuted`; `PrimaryButton` `Sign in`; at the bottom `New here?` + `Create an account` (the second in `text`).
- Create account: `KiroWordmark`; `Create account`; the same Google button; `or`; `Name`, `Email`, `Password`; `PrimaryButton` `Create account`; `Already have an account?` + `Sign in` (pops back).
- Both scroll when the content does not fit. Forgot password keeps its current flow, restyled as a kit sheet.

**Interfaces — Produces:**
- `class AppTextField extends StatelessWidget { const AppTextField({super.key, required this.label, required this.controller, this.hint, this.obscure = false, this.onToggleObscure, this.keyboardType, this.textInputAction, this.onSubmitted, this.enabled = true, this.autofillHints}); }` — label above in `kLabelStyle`, 8 px, a field of radius 12 filled `surface` with a `border` outline that turns `text` on focus; when `onToggleObscure` is given, a trailing eye with tooltip `Show password` / `Hide password`.
- `Routes.CREATE_ACCOUNT = '/create-account'` registered with `CreateAccountView` under `LoginBinding`.
- `LoginController`: `final nameController = TextEditingController();` `Future<void> createAccount()` — returns when email or password is empty or a request is out; otherwise calls `authServiceProvider.signUpWithEmail(email:, password:)` exactly once and restores `isNotLoading`. If `AuthServiceProvider` can set the account's display name without a new backend call path, `createAccount` passes the trimmed name; if it cannot, the Name field is left out of the page and that is recorded as a ruling (no dead control). `signUpWithEmail({email, password, confirmPassword})` is removed with the sheet. `signInWithEmail` and `signInWithGoogle` keep their behaviour and gain the same "one request while loading" guard where missing.

- [ ] **Step 1: Failing controller tests** (`test/login_controller_test.dart`, with a fake `AuthServiceProvider` registered in Get that counts calls and can be gated or made to fail): empty email or password → no call (Review Focus 3); `signInWithEmail` twice while the first is gated → one call; after a failing sign-in `isNotLoading` is true again; `signInWithGoogle` twice while gated → one call; `createAccount` with email and password → one `signUpWithEmail` call with those values; twice while gated → one call.
- [ ] **Step 2:** FAIL. **Step 3:** Implement the controller.
- [ ] **Step 4: Failing view tests:** sign-in shows, in order, `Kiro`, `Welcome back`, `Continue with Google`, `or`, `Email`, `Password`, `Forgot password?`, `Sign in`, `New here?`, `Create an account`; tapping `Continue with Google` calls Google sign-in once; typing both fields and tapping `Sign in` calls email sign-in once with them; while a request is out the `Sign in` button is `loading` and the fields are disabled; the eye toggles `obscureText` and its tooltip; `Create an account` opens `CreateAccountView`; `Forgot password?` opens the reset sheet. Create account shows `Create account`, `Continue with Google`, `or`, the fields, `Create account`, `Already have an account?`, `Sign in`; `Sign in` pops. Both pages at 360 × 640, text scale 1.3 and `viewInsets.bottom` 300: `tester.takeException()` is null and the primary button can be scrolled into view (Review Focus 4). No `ShaderMask` and no gradient in either page.
- [ ] **Step 5:** FAIL. **Step 6:** Implement the views and `AppTextField`; delete the sheet; register the route.
- [ ] **Step 7:** PASS; full suite (two halves) + analyze ≤ 67.
- [ ] **Step 8:** Delete the `assets/logo/` files nothing references now (`grep -rn "assets/logo/" lib pubspec.yaml flutter_launcher_icons.yaml`), and their `pubspec.yaml` lines if listed one by one.
- [ ] **Step 9:** Commit `feat(kiro): sign in and create account as plain, labelled forms`.

### Task 8: Docs and device build

**Files:**
- Modify: `CLAUDE.md` (the app's displayed name is Kiro and what must never be renamed; the palette and the accent rule; `kAppName`, `KiroMark`, `tool/make_kiro_assets.py`; a release build needs its own pub step)

- [ ] **Step 1:** Update `CLAUDE.md`. Commit `docs(kiro): the name, the tokens and the logo tooling`.
- [ ] **Step 2:** With nothing else running: `flutter build apk --release --target-platform android-arm64`. Expected: `√ Built build\app\outputs\flutter-apk\app-release.apk`. Then `git checkout -- linux macos windows`.
- [ ] **Step 3:** Only when the owner says the phone is free: install with `adb install -r`, and screenshot the launcher icon label, splash, onboarding (after the owner agrees to a data clear, or skip it), sign-in, create account, Home, a detail page, the player, News, Wallpapers and Settings. Record what was seen. If the phone is not free, record that the look was not checked on a device and say so in the final report.
