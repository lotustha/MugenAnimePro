import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart'
    show bindAudioPreferences;
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show extraLanguageNameLookup;
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/default_server_config.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:suraj_anime/app/utils/orientation_policy.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/utils/startup_config.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/firebase_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/generated/locales.g.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import 'app/routes/app_pages.dart';
import 'bindings/initial_bindings.dart';

/// Sends unhandled errors to Crashlytics.
///
/// Added because three separate faults -- a crash on rotating into fullscreen,
/// a Play error over the splash, and a season that resumed on the wrong episode
/// -- all arrived as "people are saying". The app had firebase_core and
/// analytics but no crash reporting, so every report was a rumour with no stack
/// trace, no device model and no Android version behind it, and every fix was a
/// guess shipped to production.
///
/// Only in release: a crash in debug belongs in the console in front of whoever
/// caused it, not in a dashboard.
void _reportCrashes() {
  if (kIsWeb || kDebugMode) return;

  final crashlytics = FirebaseCrashlytics.instance;
  final annotations = CrashAnnotationBudget();

  // Framework errors: failed builds, layout assertions, bad state in a widget.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    // A poster that failed to load is neither a crash nor a lead, and Flutter
    // files those under an image library of its own. They were 16,427 events
    // from 3,009 users in three days -- 60% of everything this project
    // recorded -- and almost all of it was `Failed host lookup:
    // 'image.tmdb.org'` on a viewer's own connection, or a cache file the
    // manager had already evicted. The widget shows its placeholder and the
    // app carries on. Reporting them buried every issue worth reading.
    if (details.library == 'image resource service') return;
    _describeWhere(crashlytics, annotations, details);
    // Network being the network is not a crash, whichever path it takes here:
    // a DioException/SocketException can surface through a FutureBuilder or a
    // build-time throw. Non-fatal, so they stop masquerading as crashes and
    // inflating the crash-free rate.
    if (isConnectivityNoise(details.exception) ||
        isStorageNoise(details.exception)) {
      crashlytics.recordFlutterError(details);
      return;
    }
    crashlytics.recordFlutterFatalError(details);
  };

  // What a build threw, kept for the crash it causes two frames later.
  //
  // When a widget's build throws, Flutter swaps in an ErrorWidget and carries
  // on. If the slot was a sliver, inserting the ErrorWidget's RenderErrorBox
  // throws again -- "type 'RenderErrorBox' is not a subtype of type
  // 'RenderSliver' of 'child'" -- and that one is fatal and unrecoverable.
  // Crashlytics files the two halves as unrelated issues: the one that kills
  // the app never says why, and the one that says why looks survivable. This
  // carries the cause across, once per distinct failure.
  // Its own budget: `FlutterError.onError` runs first and would have already
  // spent the shared one on this exact signature, so the cause would never be
  // written down.
  final causes = CrashAnnotationBudget();
  final fallbackErrorWidget = ErrorWidget.builder;
  ErrorWidget.builder = (details) {
    if (causes.allow(crashSignature(details))) {
      _setKey(crashlytics, 'flutter_error_widget_cause',
          fitCrashKey('${details.exception.runtimeType}: ${details.exception}'));
    }
    return fallbackErrorWidget(details);
  };

  // Everything the framework never sees -- errors off an isolate, and the async
  // gaps where a Future rejects with nobody listening.
  //
  // Note `fatal: !isConnectivityNoise(...)`. This handler returns true, so the
  // app carries on either way; "fatal" here only decides whether Crashlytics
  // counts the event against the crash-free rate. Reporting everything as fatal
  // meant a viewer on bad mobile data generated "crashes" from poster timeouts
  // while the app kept running -- 470 of the first 676 events, from an app that
  // had not actually died once.
  //
  // The stack goes through `groupableStack` because errors that arrive without
  // one would otherwise all be filed under this line -- see its doc comment.
  PlatformDispatcher.instance.onError = (error, stack) {
    _setKey(crashlytics, 'route', currentRouteName());
    crashlytics.recordError(
      error,
      groupableStack(error, stack),
      fatal: !isConnectivityNoise(error) && !isStorageNoise(error),
    );
    return true;
  };
}

/// Attaches "where was the app when this broke" to the next report.
///
/// A layout failure — the "Infinity or NaN toInt" family — arrives with a
/// stack that is framework all the way down, so the issue in the console can
/// say the app died without ever saying on which screen. The route and the
/// offending RenderObject's own description are the two things that turn that
/// into a fix, and both are already in hand here.
///
/// Once per distinct failure: the same broken frame repeats at 30Hz, and this
/// runs on the platform channel on the main thread.
void _describeWhere(FirebaseCrashlytics crashlytics,
    CrashAnnotationBudget annotations, FlutterErrorDetails details) {
  if (!annotations.allow(crashSignature(details))) return;
  _setKey(crashlytics, 'route', currentRouteName());
  flutterErrorKeys(details).forEach((key, value) {
    _setKey(crashlytics, key, value);
  });
}

/// Fire-and-forget: a key that fails to set must not take the report with it.
void _setKey(FirebaseCrashlytics crashlytics, String key, String value) {
  if (value.isEmpty) return;
  try {
    unawaited(crashlytics.setCustomKey(key, value).catchError((_) {}));
  } catch (_) {
    // No platform behind the channel. The report itself still goes.
  }
}

/// The route the user is on, or '' when GetX has not routed yet.
///
/// Never throws: it runs inside a crash handler, and `Get.currentRoute` reads
/// a navigator that may be mid-teardown.
String currentRouteName() {
  try {
    return Get.currentRoute;
  } catch (_) {
    return '';
  }
}

/// Ensures initialization of necessary services before app start
Future<void> ensureInitialized() async {
  if (kIsWeb || Platform.isWindows) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        // Mugen Pro's own project (mugenanime-7482f). It has no web app
        // registered, so this borrows the com.mugenstream.pro Android app's
        // values from android/app/google-services.json.
        apiKey: "AIzaSyCjS5Cwig2S8sax8ki90Wcsu4a9P7QiF0Q",
        authDomain: "mugenanime-7482f.firebaseapp.com",
        projectId: "mugenanime-7482f",
        storageBucket: "mugenanime-7482f.firebasestorage.app",
        messagingSenderId: "477116627826",
        appId: "1:477116627826:android:44d45dde762094658c3beb",
      ),
    );
  } else {
    await Firebase.initializeApp();
  }

  SystemChrome.setSystemUIOverlayStyle(kSystemBars);

  // Phones stay upright for the whole app. Only the player's fullscreen turns
  // the screen, and it restores this on the way out. Set once here rather than
  // per-screen so no route can leave the app rotatable behind it.
  await applyRestingOrientation();

  await GetStorage.init();
  // Loads the 18+ flag before the first request: the backend interceptor
  // reads only an already-loaded flag (see AdultModeInterceptor.live).
  AdultMode.load();
  // The titles known to be 18+, read once here so no page reads storage to
  // decide whether a title is locked.
  AdultTitles.load();
  // The manga marked 18+, the same way: the lists of the viewer's own manga
  // leave the closed ones out from the first frame.
  MangaAdultGate.load();
  // Every player's audio order: the preferred language, and the last track
  // changed to by hand, kept across launches.
  final box = GetStorage();
  bindAudioPreferences(
    read: box.read,
    write: box.write,
    preferredLanguage: () => PreferredLanguage.instance.code,
  );
  // A language the server added since this build is matched by its name.
  extraLanguageNameLookup = PreferredLanguage.instance.nameOf;
  await GetStorage.init(MangaLocal.boxName);
  await GetStorage.init(MangaDownloads.boxName);
  Get.put(FirestoreService());
}

/// Resolves to true once a usable server config exists.
///
/// Deliberately a field rather than an await in [main]: see the comment there.
late Future<bool> serverConfigReady;

/// Fetches `mugenPro/appConfig` into GetStorage, cache-first.
///
/// Startup used to await a single unguarded Firestore read. One transient
/// failure (or a slow connection) left `serverConfig` missing for the entire
/// session, which meant no API client, no content, and a frozen first screen.
/// Now: if a cached config exists the app starts immediately and refreshes in
/// the background; only a genuine first launch waits, and then with a timeout
/// and bounded retries rather than forever. The decision and the retry loop
/// live in [loadServerConfig] (lib/app/utils/startup_config.dart), which is
/// pure and unit-tested; this is only the Firestore and GetStorage wiring.
///
/// The refresh writes straight over the cached map. That is safe against a
/// concurrent lazy reader: GetStorage.write replaces the in-memory value in one
/// step, so a reader sees either the old complete config or the new complete
/// one, never a half-written mix. And [loadServerConfig] only writes on a
/// successful, non-empty read, so a refresh that fails -- however it fails --
/// leaves the previous launch's config exactly where it was.
Future<bool> _loadServerConfig(FirestoreService firestoreService) {
  final storage = GetStorage();
  // Mugen Pro: a first launch starts from the bundled seed rather than from
  // nothing (see kDefaultServerConfig), so it is never left without API
  // hosts. Firestore still refreshes it in the background.
  if (!storage.hasData('serverConfig')) {
    storage.write('serverConfig', Map<String, dynamic>.of(kDefaultServerConfig));
  } else {
    // An update from the test-ad build: swap Google's test units for ours.
    final upgraded = upgradeCachedAdUnits(storage.read('serverConfig'));
    if (upgraded != null) storage.write('serverConfig', upgraded);
  }
  final hasCachedConfig = storage.hasData('serverConfig');

  // The screenshot block (FLAG_SECURE) is scoped to the player pages — see
  // SecureScreen — so startup has nothing to apply; `secureScreen` is read
  // off this cached config when a player page opens.
  return loadServerConfig(
    hasCachedConfig: hasCachedConfig,
    fetch: () async {
      final snapshot =
          await firestoreService.getDocument(
              kServerConfigCollection, kServerConfigDocument);
      if (snapshot == null || !snapshot.exists) return null;
      final data = snapshot.data();
      return data == null ? null : Map<String, dynamic>.from(data);
    },
    save: (config) => saveServerConfig(storage, config),
    onError: (e) => debugPrint('Error fetching Firestore config: $e'),
  );
}

/// Stores a fetched `serverConfig`, unless it is the document already there.
///
/// The background refresh runs on every launch and the document rarely
/// changes; writing it back anyway encoded the whole box in the seconds when
/// Home first paints. Compared as JSON text, so nested maps and lists count,
/// and a document that cannot be compared is written, as it always was.
@visibleForTesting
Future<void> saveServerConfig(
    GetStorage storage, Map<String, dynamic> config) async {
  if (sameJson(storage.read('serverConfig'), config)) return;
  await storage.write('serverConfig', config);
}

/// Main function to run the app
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ensureInitialized();
  _reportCrashes();

  // Started, NOT awaited. This is the ANR fix.
  //
  // On a first launch with nothing cached, this can spend three 8-second
  // timeouts plus backoff — around 27 seconds — before it resolves. Awaiting it
  // here meant runApp had not been called yet, so there was no window, nothing
  // rendered, and Android counted it as an application-not-responding. Play
  // measured 1.74% user-perceived ANR against a 0.47% threshold and said
  // outright it was costing the app discoverability, with a 24% slow-cold-start
  // rate beside it.
  //
  // Waiting is not the problem; waiting with no UI on screen is. The splash now
  // waits on this future for a bounded time while it is actually drawing, and
  // routes regardless of the outcome. A config that never arrives leaves the
  // app degraded rather than dead, and ApiServiceProvider re-reads storage
  // until one turns up, so a late arrival still produces a working client.
  serverConfigReady = _loadServerConfig(Get.find<FirestoreService>());

  // The backend's list of 18+ titles, once per launch, as soon as there is a
  // backend to ask. Nothing waits for it: until it lands the list stored by
  // the last launch is used, and a failure leaves that list as it was. A
  // launch that could not reach the backend asks again when the app comes
  // back on screen (and when the network returns, see InitialBinding).
  unawaited(serverConfigReady.then((ready) async {
    if (ready) await AdultTitles.instance.refreshFromServer();
  }).catchError((Object _) {}));
  AdultTitles.instance.retryOnResume();

  Get.put(GlobalSettingsProvider());
  Get.put(NotificationService());

  LocalStorageService localStorageService = Get.put(LocalStorageService());

  runApp(
    GetMaterialApp(
      title: kAppName,
      translationsKeys: AppTranslation.translations,
      locale: localStorageService.locale,
      fallbackLocale: const Locale('en'),
      theme: darkTheme,
      darkTheme: darkTheme,
      themeMode: localStorageService.themeMode,
      initialRoute: Routes.SPLASH,
      getPages: AppPages.routes,
      initialBinding: InitialBinding(),
      // Sheets and dialogs are capped on tablets; around the guard, which
      // still decides whether there is a page at all.
      builder: (context, child) =>
          tabletSurfaces(context, guardZeroWindow(context, child)),
      // A slide is far cheaper to composite than Android's default zoom
      // transition, which drops frames on long content pages.
      defaultTransition: Transition.cupertino,
      transitionDuration: const Duration(milliseconds: 260),
    ),
  );
}

/// Holds the page tree back until the window has a size.
///
/// On a cold start from a notification or a process restore, Android can hand
/// Flutter a 0x0 window for the first frame. Every scrollable on the route
/// then lays out against nothing: a grid whose aspect ratio was derived from
/// that width gets an infinite stride, the slivers after it inherit an
/// infinite scroll offset, and the next `scrollOffset ~/ extent` throws
/// "Unsupported operation: Infinity or NaN toInt" from inside the render tree
/// -- 500+ fatals a week across four Crashlytics groups (sliver list, sliver
/// grid, PageView, carousel), none of them catchable from a widget. A frame of
/// nothing costs the user nothing; the real metrics arrive a frame later.
Widget guardZeroWindow(BuildContext context, Widget? child) {
  if (!hasUsableWindow(MediaQuery.sizeOf(context))) {
    return const ColoredBox(color: AppColors.background);
  }
  return child ?? const SizedBox.shrink();
}

/// Whether [size] is something a page can be laid out in.
bool hasUsableWindow(Size size) =>
    size.width.isFinite &&
    size.height.isFinite &&
    size.width > 0 &&
    size.height > 0;
