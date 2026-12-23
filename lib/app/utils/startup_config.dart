import 'dart:async';

/// Whether startup has to wait for the Firestore `appConfig` read at all.
///
/// The answer is simply "only when there is nothing cached". Every consumer of
/// the config -- ApiServiceProvider, LocalStorageService, RatingService,
/// AdsService -- reads it lazily from GetStorage on first use, so a cached
/// value from the previous launch is enough to draw the home screen and start
/// loading content. Blocking on the network in that case bought a fresher
/// `hindiAnimeApi` at the price of a frozen first screen on a slow connection,
/// and the config changes maybe once a month.
///
/// Pulled out as a pure function so the decision is visible and testable
/// rather than implied by which branch of [loadServerConfig] happens to await.
bool shouldBlockOnConfigFetch({required bool hasCachedConfig}) =>
    !hasCachedConfig;

/// Reads the raw `appConfig` document. Null means "nothing usable came back"
/// (missing document, empty snapshot); a throw means the read itself failed.
typedef ConfigFetch = Future<Map<String, dynamic>?> Function();

/// Persists a freshly fetched config where the lazy readers will find it.
typedef ConfigSave = FutureOr<void> Function(Map<String, dynamic> config);

/// How long one Firestore read gets before it is written off and retried.
///
/// Eight seconds, because that is roughly where "slow" turns into "dead" for
/// this read. A cold first read -- SDK handshake, auth token, then the document
/// -- measures three to five seconds on a throttled 3G profile, so eight covers
/// a bad connection with margin. Anything longer is almost always a link that
/// will never answer, and a longer ceiling only delays the retry. It also keeps
/// the whole first-launch chain (three attempts plus 1s and 2s backoff, about
/// 27s) inside the half-minute a person will tolerate before force-closing.
///
/// Note this is independent of the splash: SplashController stops waiting at
/// six seconds and opens the app degraded. The read is given longer than that
/// on purpose, so a document that lands just after the splash has moved on is
/// still saved, and the lazy readers pick it up on their next call.
const Duration kServerConfigAttemptTimeout = Duration(seconds: 8);

/// How many reads to try before giving up for this session.
const int kServerConfigAttempts = 3;

/// Loads the server config cache-first.
///
/// With a cache ([hasCachedConfig] true) this resolves true immediately and
/// refreshes in the background: the fetch is started and deliberately not
/// awaited, so a slow or dead connection costs the first screen nothing. When
/// the refresh lands it goes through [save], which is what the next launch and
/// any lazy reader sees.
///
/// Without a cache (a genuine first launch) there is nothing to show, so this
/// awaits the read -- bounded by [attemptTimeout] per attempt and [attempts]
/// attempts with exponential backoff from [backoffBase] -- and resolves false if
/// none succeed. The app tolerates that: ApiServiceProvider fails individual
/// requests rather than crashing, and keeps re-checking storage until a config
/// turns up.
///
/// A failed refresh never touches the cache. [save] is only called with a
/// non-empty document, so the worst a bad network can do is leave the previous
/// launch's config in place, which is exactly what we want. An empty document
/// counts as a failure for the same reason: a config with no fields would
/// overwrite a good one with nothing.
///
/// A timed-out read is written off for the retry loop but not abandoned: if it
/// answers later, the document is still saved (see `saveLateArrival`), so a
/// session on a slow link ends up with a config whenever one arrived at all.
///
/// Nothing in here throws. Every attempt is wrapped, including the [save],
/// because a rejected GetStorage flush on the unawaited background path would
/// otherwise surface as an unhandled async error in Crashlytics. Failures are
/// reported through [onError] instead.
///
/// Everything external is injected ([fetch], [save], [onError], the timings)
/// so this can be exercised in a plain unit test with no Firestore and no
/// GetStorage behind it.
Future<bool> loadServerConfig({
  required bool hasCachedConfig,
  required ConfigFetch fetch,
  required ConfigSave save,
  void Function(Object error)? onError,
  Duration attemptTimeout = kServerConfigAttemptTimeout,
  Duration backoffBase = const Duration(seconds: 1),
  int attempts = kServerConfigAttempts,
}) async {
  // A read that answers after its timeout is still worth keeping. `.timeout`
  // only detaches us from the pending future; Firestore keeps the request
  // alive, and on a flaky link the answer often lands a second or two late --
  // sometimes after the last retry has already been written off. Dropping it
  // would leave the session with no config over a document that did arrive.
  // Saving the same document twice (a late attempt and the retry that replaced
  // it) is harmless: both hold the server's current state.
  Future<void> saveLateArrival(Future<Map<String, dynamic>?> pending) async {
    try {
      final config = await pending;
      if (config == null || config.isEmpty) return;
      await save(config);
    } catch (e) {
      onError?.call(e);
    }
  }

  Future<bool> fetchOnce() async {
    try {
      final pending = fetch();
      Map<String, dynamic>? config;
      try {
        config = await pending.timeout(attemptTimeout);
      } on TimeoutException {
        unawaited(saveLateArrival(pending));
        rethrow;
      }
      if (config == null || config.isEmpty) return false;
      await save(config);
      return true;
    } catch (e) {
      onError?.call(e);
      return false;
    }
  }

  Future<bool> fetchWithRetries() async {
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (await fetchOnce()) return true;
      // Not after the last attempt: that wait would delay the "gave up" answer
      // for nothing.
      if (attempt < attempts - 1) {
        await Future<void>.delayed(backoffBase * (1 << attempt));
      }
    }
    return false;
  }

  if (!shouldBlockOnConfigFetch(hasCachedConfig: hasCachedConfig)) {
    // Serve the cached config now; refresh without blocking the first frame.
    // fetchWithRetries cannot reject (see above), so there is nothing to chain
    // here -- unawaited is an honest statement of intent, not a dropped error.
    unawaited(fetchWithRetries());
    return true;
  }

  return fetchWithRetries();
}
