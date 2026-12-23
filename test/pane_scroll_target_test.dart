import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/scroll_safety.dart';

/// A NaN offset handed to a scroll position is not caught anywhere: the next
/// layout divides the sliver's scrollOffset by its item extent and throws
/// "Unsupported operation: Infinity or NaN toInt" from inside performLayout,
/// every frame, until the app dies. See [paneScrollTarget].
void main() {
  group('paneScrollTarget', paneScrollTargetCases);
  group('listScrollTarget', listScrollTargetCases);
  group('shouldRevealPlaying', shouldRevealPlayingCases);
  group('firstVisibleEpisodeIndex', firstVisibleEpisodeIndexCases);
}

void paneScrollTargetCases() {
  const row = 68.0;

  test('lands the row a third of the way down the viewport', () {
    expect(
      paneScrollTarget(
          index: 20, rowHeight: row, viewport: 600, maxExtent: 4000, pixels: 0),
      20 * row - 200,
    );
  });

  test('clamps to the scrollable range', () {
    expect(
      paneScrollTarget(
          index: 0,
          rowHeight: row,
          viewport: 600,
          maxExtent: 4000,
          pixels: 900),
      0,
    );
    expect(
      paneScrollTarget(
          index: 99, rowHeight: row, viewport: 600, maxExtent: 400, pixels: 0),
      400,
    );
  });

  test('does nothing when the row is already comfortably in view', () {
    expect(
      paneScrollTarget(
          index: 3, rowHeight: row, viewport: 600, maxExtent: 4000, pixels: 0),
      isNull,
    );
  });

  test('a non-finite viewport yields no target, never NaN', () {
    for (final bad in [double.nan, double.infinity]) {
      expect(
        paneScrollTarget(
            index: 20,
            rowHeight: row,
            viewport: bad,
            maxExtent: 4000,
            pixels: 0),
        isNull,
        reason: 'viewport $bad',
      );
    }
  });

  test('a non-finite extent or position yields no target', () {
    expect(
      paneScrollTarget(
          index: 20,
          rowHeight: row,
          viewport: 600,
          maxExtent: double.infinity,
          pixels: 0),
      isNull,
    );
    expect(
      paneScrollTarget(
          index: 20,
          rowHeight: row,
          viewport: 600,
          maxExtent: 4000,
          pixels: double.nan),
      isNull,
    );
  });

  test('a negative max extent is not a clamp range', () {
    expect(
      paneScrollTarget(
          index: 20, rowHeight: row, viewport: 600, maxExtent: -1, pixels: 0),
      isNull,
    );
  });
}

/// The upright page: the episode list starts [listTop] px down a scroll view
/// that also holds the now-playing block, servers and the action card.
void listScrollTargetCases() {
  {
    test('row 0 below the fold lands a third of the way down', () {
      final t = listScrollTarget(
          listTop: 600,
          index: 0,
          rowHeight: 68,
          viewport: 500,
          maxExtent: 2000,
          pixels: 0);
      expect(t, isNotNull);
      expect(t!, closeTo(600 - 500 / 3, 0.01));
    });

    test('a row already in view does not move the page', () {
      expect(
        listScrollTarget(
            listTop: 100,
            index: 1,
            rowHeight: 68,
            viewport: 500,
            maxExtent: 2000,
            pixels: 0),
        isNull,
      );
    });

    test('clamped to the scroll range', () {
      expect(
        listScrollTarget(
            listTop: 600,
            index: 99,
            rowHeight: 68,
            viewport: 500,
            maxExtent: 2000,
            pixels: 0),
        2000,
      );
    });

    test('a non-finite list top yields no target', () {
      for (final bad in [double.nan, double.infinity]) {
        expect(
          listScrollTarget(
              listTop: bad,
              index: 0,
              rowHeight: 68,
              viewport: 500,
              maxExtent: 2000,
              pixels: 0),
          isNull,
        );
      }
    });

    test('a non-finite viewport yields no target', () {
      expect(
        listScrollTarget(
            listTop: 600,
            index: 0,
            rowHeight: 68,
            viewport: double.nan,
            maxExtent: 2000,
            pixels: 0),
        isNull,
      );
    });
  }
}

void shouldRevealPlayingCases() {
  bool decide({
    bool revealed = false,
    bool loading = false,
    bool hasEpisodes = true,
    bool gridMode = false,
    bool hasCurrent = true,
    bool infoReady = true,
  }) =>
      shouldRevealPlaying(
        revealed: revealed,
        loading: loading,
        hasEpisodes: hasEpisodes,
        gridMode: gridMode,
        hasCurrent: hasCurrent,
        infoReady: infoReady,
      );

  test('fires once everything is in', () {
    expect(decide(), isTrue);
  });

  test('waits for the servers: the episode is set before they answer', () {
    expect(decide(infoReady: false), isFalse);
  });

  test('never twice, never while loading, empty, in grid or idle', () {
    expect(decide(revealed: true), isFalse);
    expect(decide(loading: true), isFalse);
    expect(decide(hasEpisodes: false), isFalse);
    expect(decide(gridMode: true), isFalse);
    expect(decide(hasCurrent: false), isFalse);
  });

  test('the reveal measures the list top after the servers land', () {
    // Before the servers answer the list starts at 300; the pills and action
    // card then push it to 600. The decision holds off until the flip, so the
    // target is computed from the final list top and the playing row (index
    // 10) lands a third of the way down the viewport, not 300 px lower.
    const viewport = 500.0;
    const index = 10;
    var listTop = 300.0;
    var infoReady = false;
    double? fired;
    void frame() {
      if (fired == null && decide(infoReady: infoReady)) {
        fired = listScrollTarget(
            listTop: listTop,
            index: index,
            rowHeight: 68,
            viewport: viewport,
            maxExtent: 4000,
            pixels: 0);
      }
    }

    frame();
    expect(fired, isNull, reason: 'servers not in yet');
    infoReady = true;
    listTop = 600;
    frame();
    final rowTop = listTop + index * 68;
    expect(fired, closeTo(rowTop - viewport / 3, 0.01));
    expect(rowTop - fired!, closeTo(viewport / 3, 0.01));
  });
}

/// Which row is at the top edge of the list: what one layout of the watch
/// page hands the other when the tablet is turned.
void firstVisibleEpisodeIndexCases() {
  const row = 68.0;

  int? at(double offset, {double leading = 600, int count = 100}) =>
      firstVisibleEpisodeIndex(
        offset: offset,
        leadingExtent: leading,
        rowHeight: row,
        count: count,
      );

  test('null until the list is reached', () {
    expect(at(0), isNull);
    expect(at(599), isNull);
  });

  test('row boundaries: a row is first until it is fully scrolled past', () {
    expect(at(600), 0);
    expect(at(600 + 67.9), 0);
    expect(at(600 + 68), 1);
    expect(at(600 + 68 + 67.9), 1);
    expect(at(600 + 12 * row), 12);
    expect(at(600 + 12 * row + 30), 12);
  });

  test('a list that is the whole scroll view starts at offset 0', () {
    expect(at(0, leading: 0), 0);
    expect(at(5 * row, leading: 0), 5);
  });

  test('clamped at the last row: the page scrolls on past the list', () {
    expect(at(600 + 99 * row), 99);
    expect(at(600 + 100 * row + 40), 99);
    expect(at(1e7), 99);
  });

  test('a row put exactly at the top is that row, whatever the list top',
      () {
    // The hand-off jumps to listTop + index * rowHeight and the next turn
    // reads the index back from that offset. With a list top that is not a
    // whole number the subtraction can land a rounding error short of the
    // boundary; without slack that is the row before, and the list would
    // creep up a row on every turn.
    for (final leading in [0.1, 305.7, 612.3333333333334, 1000 / 3, 4321.9]) {
      for (var i = 0; i < 2000; i++) {
        final offset = leading + i * row;
        expect(at(offset, leading: leading, count: 2000), i,
            reason: 'row $i with the list at $leading');
      }
    }
  });

  test('no rows, or a measurement that is not a number: null', () {
    expect(at(700, count: 0), isNull);
    expect(at(double.nan), isNull);
    expect(at(double.infinity), isNull);
    expect(at(700, leading: double.nan), isNull);
    expect(
      firstVisibleEpisodeIndex(
          offset: 700, leadingExtent: 600, rowHeight: 0, count: 100),
      isNull,
    );
  });
}
