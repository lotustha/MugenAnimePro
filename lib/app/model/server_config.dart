class ServerConfig {
  /// Referer/Origin presented to the Hindi backend and to the embed players.
  /// Server-controlled so the value can follow the source site (currently
  /// animesky.top) without shipping a release.
  static const String defaultRefererHindiAnime = 'https://animesky.top/';
  static const String defaultAnikotoApi =
      'https://api.mugenstream.fun/anime/anikoto';

  final String animeServer;
  final String hindiAnimeApi;

  /// Sub/Dub catalogue: the anikoto provider of the Cooren API.
  final String anikotoApi;
  final String refererHindiAnime;
  final String externalAnimeServer;
  final String externalMangaServer;
  final String mangaServer;
  final bool externalServer;
  final bool showAds;
  final String userDataServer;
  final bool isAdmob;
  final String noonMLAdmobID;
  final String noonMLAdmobInterstitialID;
  final String noonMLAdmobRewardID;

  /// Whether the window blocks screenshots and screen recording (FLAG_SECURE).
  ///
  /// A missing field means blocked, so this can only ever *release* the
  /// block: setting `secureScreen: false` in the Firestore appConfig turns it
  /// off remotely, without a release, for builds that still raise it. Builds
  /// from 2026-09-03 on do not — `SecureScreen.enabled` is false there.
  final bool secureScreen;

  /// Whether the watch party feature is enabled for this deployment.
  ///
  /// When false (the default), the watch party UI and endpoints are hidden.
  /// Setting `watchPartyEnabled: true` in the Firestore appConfig enables the
  /// feature remotely without a release.
  final bool watchPartyEnabled;

  /// Whether the News tab is shown.
  ///
  /// A missing field means on, so this can only ever *remove* the tab:
  /// setting `newsEnabled: false` in the Firestore appConfig takes it out of
  /// every installed build, which answers a takedown complaint without a
  /// release. `true`, or removing the field, brings it back. The shell reads
  /// it once at launch, so a change shows from the next start of the app.
  final bool newsEnabled;

  /// Whether the Wallpapers tab is shown.
  ///
  /// A missing field means on. Setting `wallpapersEnabled: false` in the
  /// Firestore appConfig takes the tab out of every installed build; `true`,
  /// or removing the field, brings it back. It is the only brake on the
  /// wallpaper catalogue, which the app cannot filter: what the server lists
  /// is what the grid shows. Read once at launch, like [newsEnabled].
  final bool wallpapersEnabled;

  /// Builds below this versionCode are pushed through Play's *blocking* update
  /// flow on launch; at or above it, updates download quietly in the background.
  ///
  /// Server-controlled on purpose: raising this in the Firestore appConfig is
  /// what moves everyone onto a critical fix without shipping a release. 0 —
  /// the default, and what a missing field resolves to — forces nobody.
  final int minSupportedVersionCode;

  ServerConfig({
    required this.animeServer,
    required this.hindiAnimeApi,
    this.refererHindiAnime = defaultRefererHindiAnime,
    required this.externalAnimeServer,
    required this.externalServer,
    required this.externalMangaServer,
    required this.mangaServer,
    required this.userDataServer,
    this.showAds = true,
    this.isAdmob = false,
    this.noonMLAdmobID = '',
    this.noonMLAdmobInterstitialID = '',
    this.noonMLAdmobRewardID = '',
    this.minSupportedVersionCode = 0,
    this.anikotoApi = defaultAnikotoApi,
    this.secureScreen = true,
    this.watchPartyEnabled = false,
    this.newsEnabled = true,
    this.wallpapersEnabled = true,
  });

  /// Placeholder used while the real config hasn't arrived yet, so callers get
  /// a request that fails cleanly instead of a LateInitializationError.
  factory ServerConfig.empty() => ServerConfig(
        animeServer: '',
        hindiAnimeApi: '',
        externalAnimeServer: '',
        externalServer: false,
        externalMangaServer: '',
        mangaServer: '',
        userDataServer: '',
      );

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    return ServerConfig(
      animeServer: json['animeServer'] ?? '',
      hindiAnimeApi: json['hindiAnimeApi'] ?? '',
      // Blank/absent (older cached configs) falls back to the source site
      // rather than an empty Referer, which some embed hosts reject.
      refererHindiAnime:
          (json['refererHindiAnime'] as String?)?.isNotEmpty == true
              ? json['refererHindiAnime'] as String
              : defaultRefererHindiAnime,
      showAds: json['showAds'] ?? true,
      // Accepts int or string: the Firestore console types a number as text
      // unless the field was explicitly created as a number.
      minSupportedVersionCode:
          int.tryParse('${json['minSupportedVersionCode'] ?? 0}') ?? 0,
      externalServer: json['externalServer'] ?? false,
      externalAnimeServer: json['externalAnimeServer'] ?? '',
      externalMangaServer: json['externalMangaServer'] ?? '',
      mangaServer: json['mangaServer'] ?? '',
      userDataServer: json['userDataServer'] ?? '',
      isAdmob: json['isAdmob'] ?? false,
      noonMLAdmobID: json['noonMLAdmobID'] ?? '',
      noonMLAdmobInterstitialID: json['noonMLAdmobInterstitialID'] ?? '',
      noonMLAdmobRewardID: json['noonMLAdmobRewardID'] ?? '',
      anikotoApi: (json['anikotoApi'] as String?)?.trim().isNotEmpty == true
          ? (json['anikotoApi'] as String).trim()
          : defaultAnikotoApi,
      secureScreen: json['secureScreen'] ?? true,
      // --dart-define=FORCE_WATCH_PARTY=true forces the feature on in a local
      // test build regardless of appConfig; absent (the default) it is inert.
      watchPartyEnabled: const bool.fromEnvironment('FORCE_WATCH_PARTY') ||
          (json['watchPartyEnabled'] ?? false),
      // Only an explicit `false` turns a tab off: a missing field, or one
      // the console typed as text or a number, leaves it on. There is no
      // build-time override for these two.
      newsEnabled: json['newsEnabled'] != false,
      wallpapersEnabled: json['wallpapersEnabled'] != false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'animeServer': animeServer,
      'hindiAnimeApi': hindiAnimeApi,
      'refererHindiAnime': refererHindiAnime,
      'showAds': showAds,
      'minSupportedVersionCode': minSupportedVersionCode,
      'externalAnimeServer': externalAnimeServer,
      'externalServer': externalServer,
      'externalMangaServer': externalMangaServer,
      'mangaServer': mangaServer,
      'userDataServer': userDataServer,
      'isAdmob': isAdmob,
      'noonMLAdmobID': noonMLAdmobID,
      'noonMLAdmobInterstitialID': noonMLAdmobInterstitialID,
      'noonMLAdmobRewardID': noonMLAdmobRewardID,
      'anikotoApi': anikotoApi,
      'secureScreen': secureScreen,
      'watchPartyEnabled': watchPartyEnabled,
      'newsEnabled': newsEnabled,
      'wallpapersEnabled': wallpapersEnabled,
    };
  }
}
