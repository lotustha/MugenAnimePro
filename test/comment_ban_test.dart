import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/community_rules.dart';

Map<String, Object?> _payload({
  bool permanent = false,
  int? remainingSeconds = 2 * 86400 + 4 * 3600 + 13 * 60,
  String serverNow = '2026-12-16T10:00:00Z',
}) =>
    {
      'status': 'success',
      'banned': true,
      'rule': 'abuse',
      'ruleTitle': 'Be respectful',
      'ruleText': 'No insults.',
      'reason': 'Repeated abusive comments.',
      'evidence': [
        {
          'source': 'comment',
          'commentId': 7,
          'body': 'line one\nline two',
          'title': 'One Piece',
          'season': 2,
          'episode': 7,
          'targetType': 'episode',
          'createdAt': '2026-11-02T08:00:00Z',
        },
        {'source': 'party', 'body': 'chat line', 'title': null},
        {'body': ''}, // dropped: nothing to show
      ],
      'createdAt': '2026-12-15T16:58:50Z',
      'expiresAt': permanent ? null : '2026-12-18T14:13:00Z',
      'permanent': permanent,
      'remainingSeconds': permanent ? null : remainingSeconds,
      'serverNow': serverNow,
    };

void main() {
  group('formatBanRemaining', () {
    test('days show hours and minutes', () {
      expect(formatBanRemaining(const Duration(days: 2, hours: 4, minutes: 13)),
          '2d 4h 13m');
      expect(
          formatBanRemaining(const Duration(days: 1, minutes: 5, seconds: 59)),
          '1d 0h 05m');
    });
    test('under a day the seconds tick', () {
      expect(
          formatBanRemaining(
              const Duration(hours: 4, minutes: 13, seconds: 20)),
          '4h 13m 20s');
      expect(
          formatBanRemaining(const Duration(minutes: 3, seconds: 7)), '3m 07s');
      expect(formatBanRemaining(const Duration(seconds: 9)), '9s');
    });
    test('never negative', () {
      expect(formatBanRemaining(Duration.zero), '0s');
      expect(formatBanRemaining(const Duration(seconds: -30)), '0s');
    });
  });

  group('CommentBan.fromJson', () {
    test('not banned is null', () {
      expect(
          CommentBan.fromJson(
              {'banned': false, 'serverNow': '2026-12-16T10:00:00Z'}),
          isNull);
      expect(CommentBan.fromJson(null), isNull);
      expect(CommentBan.fromJson('x'), isNull);
    });

    test('timed ban: fields, evidence and context labels', () {
      final ban = CommentBan.fromJson(_payload(),
          elapsedSinceReceipt: () => Duration.zero)!;
      expect(ban.permanent, isFalse);
      expect(ban.ruleTitle, 'Be respectful');
      expect(ban.reason, 'Repeated abusive comments.');
      expect(ban.evidence, hasLength(2));
      expect(ban.evidence.first.body, 'line one\nline two');
      expect(ban.evidence.first.context, 'One Piece · S2 E7');
      expect(ban.evidence.last.context, 'Watch party chat');
      expect(ban.remaining, const Duration(days: 2, hours: 4, minutes: 13));
    });

    test('permanent ban has no countdown and never expires', () {
      final ban = CommentBan.fromJson(_payload(permanent: true),
          elapsedSinceReceipt: () => const Duration(days: 9999))!;
      expect(ban.permanent, isTrue);
      expect(ban.remaining, isNull);
      expect(ban.isExpired, isFalse);
    });

    test('season 1 reads as "Episode N"', () {
      final e = BanEvidence.fromJson(
          {'body': 'x', 'title': 'Naruto', 'season': 1, 'episode': 12})!;
      expect(e.context, 'Naruto · Episode 12');
    });

    test('error bodies from comments and party.php', () {
      expect(
          CommentBan.fromErrorBody(
              {'status': 'error', 'code': 'comment_banned', 'ban': _payload()}),
          isNotNull);
      expect(
          CommentBan.fromErrorBody(
              {'error': 'x', 'code': 'comment_banned', 'ban': _payload()}),
          isNotNull);
      expect(
          CommentBan.fromErrorBody({
            'status': 'error',
            'message': 'You are commenting too quickly.'
          }),
          isNull);
    });
  });

  group('countdown runs on the server clock', () {
    test('advances with elapsed time and reaches zero exactly once', () {
      var elapsed = Duration.zero;
      final ban = CommentBan.fromJson(_payload(remainingSeconds: 90),
          elapsedSinceReceipt: () => elapsed)!;
      expect(ban.remaining, const Duration(seconds: 90));
      elapsed = const Duration(seconds: 60);
      expect(ban.remaining, const Duration(seconds: 30));
      expect(ban.isExpired, isFalse);
      elapsed = const Duration(seconds: 90);
      expect(ban.remaining, Duration.zero);
      expect(ban.isExpired, isTrue);
      elapsed = const Duration(seconds: 200);
      expect(ban.remaining, Duration.zero, reason: 'clamped, never negative');
    });

    test('a wrong phone clock does not change the time left', () {
      // serverNow from the payload is the only anchor; DateTime.now() on the
      // phone (here: far in the future relative to the server) is not used.
      final ban = CommentBan.fromJson(
          _payload(remainingSeconds: 3600, serverNow: '2020-01-01T00:00:00Z'),
          elapsedSinceReceipt: () => const Duration(minutes: 10))!;
      expect(ban.remaining, const Duration(minutes: 50));
      expect(ban.isExpired, isFalse);
    });

    test('remainingSeconds wins over expiresAt when they disagree', () {
      final ban = CommentBan.fromJson(_payload(remainingSeconds: 10),
          elapsedSinceReceipt: () => Duration.zero)!;
      expect(ban.remaining, const Duration(seconds: 10));
    });
  });

  group('CommunityRules', () {
    test('fallback has the seven rules in order', () {
      expect(CommunityRules.fallback.rules.map((r) => r.id).toList(), [
        'abuse',
        'sexual',
        'hate',
        'spam',
        'flooding',
        'impersonation',
        'other'
      ]);
    });
    test('server copy parses; garbage falls back to null', () {
      final r = CommunityRules.fromJson({
        'status': 'success',
        'title': 'Community rules',
        'intro': 'hi',
        'rules': [
          {'id': 'abuse', 'title': 'Be respectful', 'text': 't'},
          'junk',
        ],
      })!;
      expect(r.rules, hasLength(1));
      expect(r.watchingNote, CommunityRules.fallback.watchingNote);
      expect(CommunityRules.fromJson({'status': 'error'}), isNull);
      expect(
          CommunityRules.fromJson({'status': 'success', 'rules': []}), isNull);
    });
  });
}
