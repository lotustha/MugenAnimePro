/// The community rules every app shows, from `GET /comments/rules`.
///
/// [CommunityRules.fallback] is the same text bundled in the app, so the rules
/// page still works offline or before the first fetch. The server copy wins
/// whenever it loads, so wording can change without a release.
class CommunityRule {
  final String id;
  final String title;
  final String text;
  const CommunityRule(
      {required this.id, required this.title, required this.text});
}

class CommunityRules {
  final String title;
  final String intro;
  final List<CommunityRule> rules;
  final String enforcement;
  final String watchingNote;

  const CommunityRules({
    required this.title,
    required this.intro,
    required this.rules,
    required this.enforcement,
    required this.watchingNote,
  });

  static CommunityRules? fromJson(Object? raw) {
    if (raw is! Map || raw['status'] != 'success' || raw['rules'] is! List) {
      return null;
    }
    final rules = <CommunityRule>[];
    for (final r in raw['rules'] as List) {
      if (r is! Map) continue;
      final id = r['id'], title = r['title'], text = r['text'];
      if (id is String && title is String && text is String) {
        rules.add(CommunityRule(id: id, title: title, text: text));
      }
    }
    if (rules.isEmpty) return null;
    String s(String key) =>
        raw[key] is String ? raw[key] as String : (_fallbackField(key) ?? '');
    return CommunityRules(
      title: s('title'),
      intro: s('intro'),
      rules: rules,
      enforcement: s('enforcement'),
      watchingNote: s('watchingNote'),
    );
  }

  static String? _fallbackField(String key) => switch (key) {
        'title' => fallback.title,
        'intro' => fallback.intro,
        'enforcement' => fallback.enforcement,
        'watchingNote' => fallback.watchingNote,
        _ => null,
      };

  /// Mirrors `cban_rules_payload()` in the backend's comment_bans.php.
  static const CommunityRules fallback = CommunityRules(
    title: 'Community rules',
    intro:
        'Comments, replies and watch-party chat are for anime fans of all ages. Keep them friendly so everyone can enjoy them.',
    rules: [
      CommunityRule(
          id: 'abuse',
          title: 'Be respectful',
          text:
              'No insults, threats, bullying or gaali aimed at other viewers or anyone else. Disagree about the anime, not the person.'),
      CommunityRule(
          id: 'sexual',
          title: 'Keep it clean',
          text:
              'No sexual comments, sexual jokes about characters, or explicit links. Many of our viewers are young.'),
      CommunityRule(
          id: 'hate',
          title: 'No hate or slurs',
          text:
              "No attacks on or slurs about anyone's religion, caste, race, nationality, gender, sexuality or disability."),
      CommunityRule(
          id: 'spam',
          title: 'No spam, scams or self-promotion',
          text:
              'No ads, referral or download links, channel or group plugs, or asking people to message you somewhere else.'),
      CommunityRule(
          id: 'flooding',
          title: "Don't flood",
          text:
              "Don't post the same thing again and again, mash the keyboard, or post walls of emoji that bury the real conversation."),
      CommunityRule(
          id: 'impersonation',
          title: 'Be yourself',
          text:
              "Don't pretend to be another viewer, a moderator or the app team."),
      CommunityRule(
          id: 'other',
          title: 'Keep the community safe',
          text:
              "Don't share anyone's personal details, and don't post anything else that harms the community. Moderators may act on anything that breaks the spirit of these rules."),
    ],
    enforcement:
        'Moderators review reported comments. Breaking a rule can stop you from commenting for 1, 3, 7 or 30 days, or permanently for serious or repeated cases. If that happens, the app shows which rule was broken, the comments involved and when you can comment again.',
    watchingNote:
        'A ban only stops commenting, replies, reports and party chat. Watching is never affected.',
  );
}
