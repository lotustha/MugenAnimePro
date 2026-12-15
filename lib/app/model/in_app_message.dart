/// Pull-based message from the MugenStream REST API
/// (`GET /api/in-app-messages`). Distinct from [InAppMessage], which is the
/// FCM push-overlay payload.
enum MugenMessageStyle { info, promo, warning, alert }

class MugenStreamMessage {
  final String id;
  final String title;
  final String body;
  final String? imageUrl;
  final String? buttonText;
  final String? buttonUrl;
  final MugenMessageStyle style;
  final String? targetApp;
  final bool persistent;
  final bool cancelable;
  final int priority;
  final bool active;

  /// Server timestamp of the last edit/redeploy. Used to version local
  /// seen/clicked bookkeeping so a redeployed message shows again.
  final String updatedAt;

  MugenStreamMessage.fromJson(Map<String, dynamic> j)
      : id = j['id'] ?? '',
        title = j['title'] ?? '',
        body = j['body'] ?? '',
        imageUrl = j['imageUrl'],
        buttonText = j['buttonText'],
        buttonUrl = j['buttonUrl'],
        style = MugenMessageStyle.values.firstWhere(
            (s) => s.name == (j['style'] ?? 'info'),
            orElse: () => MugenMessageStyle.info),
        targetApp = j['targetApp'],
        persistent = j['persistent'] ?? false,
        cancelable = j['cancelable'] ?? true,
        priority = j['priority'] ?? 0,
        active = j['active'] ?? true,
        updatedAt = j['updatedAt'] ?? '';
}

class InAppMessage {
  final String style; // "banner" | "modal"
  final String title;
  final String body;
  final String? imageUrl;
  final String? ctaLabel;
  final String? ctaAction; // "url" | "deeplink" | "dismiss"
  final String? ctaTarget;
  final bool dismissible;

  InAppMessage({
    required this.style,
    required this.title,
    required this.body,
    this.imageUrl,
    this.ctaLabel,
    this.ctaAction,
    this.ctaTarget,
    required this.dismissible,
  });

  factory InAppMessage.fromData(Map<String, dynamic> d) => InAppMessage(
        style: d['style'] ?? 'banner',
        title: d['title'] ?? '',
        body: d['body'] ?? '',
        imageUrl: d['imageUrl'],
        ctaLabel: d['ctaLabel'],
        ctaAction: d['ctaAction'],
        ctaTarget: d['ctaTarget'],
        dismissible: (d['dismissible'] ?? 'true') == 'true',
      );
}
