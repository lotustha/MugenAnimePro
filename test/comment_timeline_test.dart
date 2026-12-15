import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/comment_service.dart';

AnimeComment _c(int id, {int? at, int reactions = 0}) => AnimeComment(
      id: id,
      uid: 'u$id',
      displayName: 'User $id',
      body: 'comment $id',
      createdAt: '2026-08-19 10:00:00',
      videoPosition: at,
      reactionCount: reactions,
    );

void main() {
  group('EpisodeCommentTimeline.candidatesAt', () {
    final timeline = EpisodeCommentTimeline(
      total: 9,
      anchored: [_c(1, at: 30), _c(2, at: 120), _c(3, at: 130)],
      recent: [_c(9)],
    );

    test('a comment written at this second is the first candidate', () {
      expect(timeline.candidatesAt(120).first.id, 2);
    });

    test('inside the window, nearest first', () {
      // 118s is 2s from #2 and 12s from #3; both are inside the default 30s
      // window, so both are offered and the closer one leads.
      final near = timeline.candidatesAt(118);
      expect(near.map((c) => c.id), [2, 3]);
    });

    test('outside the window nothing is anchored here', () {
      // The card falls back to its recent pool rather than showing a comment
      // about a scene a minute away.
      expect(timeline.candidatesAt(300), isEmpty);
    });

    test('the window is symmetric', () {
      expect(timeline.candidatesAt(0).map((c) => c.id), [1]);
      expect(timeline.candidatesAt(61), isEmpty);
    });

    test('an equal distance is broken by reactions, then by id', () {
      final tied = EpisodeCommentTimeline(
        total: 3,
        anchored: [
          _c(5, at: 100, reactions: 1),
          _c(6, at: 120, reactions: 9),
          _c(7, at: 100, reactions: 1),
        ],
      );
      // 110s sits exactly between all three, so nothing about distance can
      // order them; the busier comment wins and the older id breaks the rest.
      expect(tied.candidatesAt(110).map((c) => c.id), [6, 5, 7]);
    });

    test('the order is stable across repeated calls', () {
      // The card recomputes this on every playhead tick. An order that could
      // differ between two calls at the same second would make it reshuffle
      // itself for no reason the viewer can see.
      expect(timeline.candidatesAt(118).map((c) => c.id).toList(),
          timeline.candidatesAt(118).map((c) => c.id).toList());
    });

    test('an empty timeline offers nothing', () {
      expect(const EpisodeCommentTimeline().candidatesAt(10), isEmpty);
      expect(const EpisodeCommentTimeline().isEmpty, isTrue);
    });
  });

  group('EpisodeCommentTimeline.fallbackAt', () {
    final timeline = EpisodeCommentTimeline(
      total: 4,
      recent: [_c(1), _c(2, at: 60), _c(3, at: 2700)],
    );

    test('a comment anchored far ahead is not shown to someone behind it', () {
      // The card puts this in front of someone who did not ask to read it, so
      // "he dies at 45:12" must not arrive two minutes into the episode.
      expect(timeline.fallbackAt(120).map((c) => c.id), [1, 2]);
    });

    test('a comment anchored behind the viewer is fine', () {
      expect(timeline.fallbackAt(3000).map((c) => c.id), [1, 2, 3]);
    });

    test('the grace window matches the anchor window', () {
      // A comment must not be eligible as "about this moment" and excluded as
      // "from later" at the same second.
      expect(timeline.fallbackAt(30).map((c) => c.id), [1, 2]);
      expect(timeline.fallbackAt(29).map((c) => c.id), [1]);
    });

    test('unanchored comments are never filtered', () {
      // Nothing can be inferred about where they belong, and they are exactly
      // as spoilery as the thread has always been.
      final onlyPlain = EpisodeCommentTimeline(total: 1, recent: [_c(1)]);
      expect(onlyPlain.fallbackAt(5).single.id, 1);
    });

    test('second zero is unfiltered', () {
      // Both "not started" and "this embed reports no position at all". With no
      // playhead there is no ahead, and on a wrapped embed this pool is the only
      // thing the card can ever show.
      expect(timeline.fallbackAt(0).map((c) => c.id), [1, 2, 3]);
    });
  });

  group('EpisodeCommentTimeline.fromJson', () {
    test('sorts the anchored set by position', () {
      // The server orders it by reactions so its 100-row cap keeps the best
      // comments, which leaves the list in an order the playhead cannot be
      // matched against.
      final t = EpisodeCommentTimeline.fromJson({
        'status': 'success',
        'total': 3,
        'anchored': [
          {'id': 1, 'uid': 'a', 'body': 'x', 'videoPosition': 200},
          {'id': 2, 'uid': 'b', 'body': 'y', 'videoPosition': 10},
        ],
        'recent': [
          {'id': 3, 'uid': 'c', 'body': 'z'},
        ],
      });
      expect(t.total, 3);
      expect(t.anchored.map((c) => c.id), [2, 1]);
      expect(t.recent.single.id, 3);
    });

    test('a row with no position never reaches the anchored set', () {
      final t = EpisodeCommentTimeline.fromJson({
        'status': 'success',
        'total': 1,
        'anchored': [
          {'id': 1, 'uid': 'a', 'body': 'x'},
        ],
      });
      expect(t.anchored, isEmpty);
    });

    test('a failed or malformed response is an empty timeline', () {
      expect(EpisodeCommentTimeline.fromJson(null).isEmpty, isTrue);
      expect(EpisodeCommentTimeline.fromJson({'status': 'error'}).isEmpty, isTrue);
      expect(EpisodeCommentTimeline.fromJson('nonsense').isEmpty, isTrue);
    });
  });

  group('AnimeComment against a server that predates the new columns', () {
    test('the added fields parse to null instead of throwing', () {
      final c = AnimeComment.fromJson({
        'id': 4,
        'uid': 'abc',
        'displayName': 'Rahul',
        'body': 'bro this fight is insane',
        'createdAt': '2026-08-19 10:00:00',
      });
      expect(c, isNotNull);
      expect(c!.videoPosition, isNull);
      expect(c.photoUrl, isNull);
      expect(c.createdAtIso, isNull);
    });

    test('an empty string is the same as absent', () {
      // A blank photoUrl reaching ProfileAvatar would be a network fetch of
      // nothing; a blank timestamp would parse to no age at all.
      final c = AnimeComment.fromJson({
        'id': 5,
        'uid': 'abc',
        'body': 'x',
        'photoUrl': '',
        'createdAtIso': '  ',
      });
      expect(c!.photoUrl, isNull);
      expect(c.createdAtIso, isNull);
    });

    test('copyWith after a like keeps the timecode, avatar and instant', () {
      final c = AnimeComment(
        id: 6,
        uid: 'abc',
        displayName: 'Rahul',
        body: 'x',
        createdAt: '2026-08-19 10:00:00',
        createdAtIso: '2026-08-19T10:00:00+00:00',
        photoUrl: 'avatar:3',
        videoPosition: 84,
        isVip: true,
      );
      final liked = c.copyWith(reactionCount: 1, myReaction: true);
      expect(liked.videoPosition, 84);
      expect(liked.photoUrl, 'avatar:3');
      expect(liked.createdAtIso, '2026-08-19T10:00:00+00:00');
      expect(liked.isVip, isTrue);
    });
  });
}
