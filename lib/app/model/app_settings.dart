class AppSettings {
  static const String kGlobalAppSettingsKey = 'globalSettings';
  GeneralSettings general;
  NotificationSettings notifications;
  AdvancedSettings advanced;

  AppSettings({
    required this.general,
    required this.notifications,
    required this.advanced,
  });

  Map<String, dynamic> toJson() => {
        'general': general.toJson(),
        'notifications': notifications.toJson(),
        'advanced': advanced.toJson(),
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        general: GeneralSettings.fromJson(json['general']),
        notifications: NotificationSettings.fromJson(json['notifications']),
        advanced: AdvancedSettings.fromJson(json['advanced']),
      );
}

/// Which surface plays episodes: our own native player, or the web player.
enum PlayerPreference { native, web }

class GeneralSettings {
  bool forcedExternalServer;
  String language;
  bool show18PlusContent;

  /// `native` | `web`. Stored as a string so the blob stays plain JSON; read
  /// and write it through [player].
  String playerMode;

  GeneralSettings({
    required this.forcedExternalServer,
    required this.language,
    required this.show18PlusContent,
    this.playerMode = 'native',
  });

  /// Anything other than `web` (including a missing or unknown value) is native.
  PlayerPreference get player =>
      playerMode == 'web' ? PlayerPreference.web : PlayerPreference.native;

  set player(PlayerPreference value) => playerMode = value.name;

  Map<String, dynamic> toJson() => {
        'forcedExternalServer': forcedExternalServer,
        'language': language,
        'show18PlusContent': show18PlusContent,
        'playerMode': playerMode,
      };

  factory GeneralSettings.fromJson(Map<String, dynamic> json) =>
      GeneralSettings(
        forcedExternalServer: json['forcedExternalServer'],
        language: json['language'],
        show18PlusContent: json['show18PlusContent'] ?? false,
        playerMode: json['playerMode'] == 'web' ? 'web' : 'native',
      );
}

class NotificationSettings {
  bool newEpisodeAlerts;
  bool animeRecommendations;
  bool commentReplies;
  bool commentLikes;

  /// Off by default, unlike every other notification setting here.
  ///
  /// It is the highest-volume and least personal of the three — one busy title
  /// can fire all evening. An app that starts pushing other people's chatter
  /// without being asked gets its notifications switched off wholesale, which
  /// takes the episode alerts people actually want down with it.
  bool commentsOnFavourites;

  /// The three comment flags are optional-with-defaults rather than `required`
  /// so adding them did not have to touch every construction site for a
  /// feature most of them do not care about.
  NotificationSettings({
    required this.newEpisodeAlerts,
    required this.animeRecommendations,
    this.commentReplies = true,
    this.commentLikes = true,
    this.commentsOnFavourites = false,
  });

  Map<String, dynamic> toJson() => {
        'newEpisodeAlerts': newEpisodeAlerts,
        'animeRecommendations': animeRecommendations,
        'commentReplies': commentReplies,
        'commentLikes': commentLikes,
        'commentsOnFavourites': commentsOnFavourites,
      };

  /// The `??` on the three comment keys is load-bearing, not decoration: every
  /// install already has a settings blob saved without them, and the unguarded
  /// reads above would hand `null` to a `bool` and throw — leaving the whole
  /// settings screen unable to load after the upgrade.
  factory NotificationSettings.fromJson(Map<String, dynamic> json) =>
      NotificationSettings(
        newEpisodeAlerts: json['newEpisodeAlerts'],
        animeRecommendations: json['animeRecommendations'],
        commentReplies: json['commentReplies'] ?? true,
        commentLikes: json['commentLikes'] ?? true,
        commentsOnFavourites: json['commentsOnFavourites'] ?? false,
      );
}

class AdvancedSettings {
  bool cacheEnabled;
  bool reportIssues;
  bool watchHistoryEnabled;

  AdvancedSettings({
    required this.cacheEnabled,
    required this.reportIssues,
    required this.watchHistoryEnabled,
  });

  Map<String, dynamic> toJson() => {
        'cacheEnabled': cacheEnabled,
        'reportIssues': reportIssues,
        'watchHistoryEnabled': watchHistoryEnabled,
      };

  factory AdvancedSettings.fromJson(Map<String, dynamic> json) =>
      AdvancedSettings(
        cacheEnabled: json['cacheEnabled'],
        reportIssues: json['reportIssues'],
        watchHistoryEnabled: json['watchHistoryEnabled'],
      );
}

class AboutSupport {
  String privacyPolicyUrl;
  String termsOfServiceUrl;
  String appVersion;
  String contactSupportEmail;
  bool favoriteListEnabled;

  AboutSupport({
    required this.privacyPolicyUrl,
    required this.termsOfServiceUrl,
    required this.appVersion,
    required this.contactSupportEmail,
    required this.favoriteListEnabled,
  });

  Map<String, dynamic> toJson() => {
        'privacyPolicyUrl': privacyPolicyUrl,
        'termsOfServiceUrl': termsOfServiceUrl,
        'appVersion': appVersion,
        'contactSupportEmail': contactSupportEmail,
        'favoriteListEnabled': favoriteListEnabled,
      };

  factory AboutSupport.fromJson(Map<String, dynamic> json) => AboutSupport(
        privacyPolicyUrl: json['privacyPolicyUrl'],
        termsOfServiceUrl: json['termsOfServiceUrl'],
        appVersion: json['appVersion'],
        contactSupportEmail: json['contactSupportEmail'],
        favoriteListEnabled: json['favoriteListEnabled'],
      );
}
