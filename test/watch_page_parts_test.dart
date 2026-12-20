import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/download_picker_sheet.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/episode_card.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_page_parts.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

Widget host(Widget child, {double width = 400, double scale = 1}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

const show = 'The Bad Guys: Breaking In';

/// An EpisodeCard as the list hosts it: inside the fixed 68 px extent.
Widget row({
  required Episode ep,
  Episode? current,
  VoidCallback? onTap,
  double scale = 1,
  double width = 400,
}) =>
    host(
      SizedBox(
        height: 68,
        child: EpisodeCard(
          episode: ep.obs,
          currentPlayingEpisode: current,
          loadVideoLink: onTap,
          animeTitle: show,
        ),
      ),
      scale: scale,
      width: width,
    );

/// An AdsService with nothing behind it: only the ad-free window is read.
class _QuietAds extends AdsService {
  @override
  // ignore: must_call_super
  void onInit() {}
}

Color? iconColour(WidgetTester t, IconData icon) =>
    t.widget<Icon>(find.byIcon(icon)).color;

void main() {
  tearDown(Get.reset);
  viewControlCases();

  group('NowPlayingBlock', () {
    testWidgets('title in the headline face, meta line and one language badge',
        (t) async {
      await t.pumpWidget(host(const NowPlayingBlock(
        title: show,
        line: 'S1  ·  E1',
        language: CatalogueId.hindi,
      )));
      final style = t.widget<Text>(find.text(show)).style!;
      expect(style.fontFamily, KiroTokens.displayFont);
      expect(style.fontSize, 20);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.color, KiroTokens.onSurface);
      expect(t.widget<Text>(find.text(show)).maxLines, 2);
      expect(find.byType(MetaLine), findsOneWidget);
      expect(find.text('S1  ·  E1'), findsOneWidget);
      expect(find.byType(LanguageBadge), findsOneWidget);
      expect(find.text('Hindi'), findsOneWidget);
    });

    testWidgets('trailing sits on the meta row; no language, no badge',
        (t) async {
      await t.pumpWidget(host(const NowPlayingBlock(
        title: show,
        line: 'E1',
        trailing: Text('Ad-free 41:00'),
      )));
      expect(find.byType(LanguageBadge), findsNothing);
      expect(find.text('Ad-free 41:00'), findsOneWidget);
    });

    testWidgets('long title and line at 1.3x in 360 px do not overflow',
        (t) async {
      await t.pumpWidget(host(
        NowPlayingBlock(
          title: '$show ' * 6,
          line: 'S1  ·  E1  ·  ${'A very long episode title ' * 4}',
          language: CatalogueId.hindi,
          trailing: const Text('Ad-free 41:00'),
        ),
        width: 360,
        scale: 1.3,
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('WatchActionTile', () {
    testWidgets('active draws a brand ring with the progress; tap fires',
        (t) async {
      var taps = 0;
      await t.pumpWidget(host(SizedBox(
        width: 100,
        child: WatchActionTile(
          icon: Icons.downloading_rounded,
          label: '45%',
          onTap: () => taps++,
          active: true,
          progress: 0.45,
        ),
      )));
      final ring = t.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator));
      expect(ring.value, 0.45);
      expect(ring.color, KiroTokens.primary);
      expect(ring.strokeWidth, 2);
      // No colour given: the icon is the page's text colour.
      expect(iconColour(t, Icons.downloading_rounded), KiroTokens.onSurface);
      expect(t.getSize(find.byType(WatchActionTile)).height, 64);
      final label = t.widget<Text>(find.text('45%')).style!;
      expect(label.fontSize, 12);
      expect(label.color, KiroTokens.onSurfaceVariant);
      await t.tap(find.byType(WatchActionTile));
      expect(taps, 1);
    });

    testWidgets('inactive has no ring, icon colour passes through', (t) async {
      await t.pumpWidget(host(SizedBox(
        width: 100,
        child: WatchActionTile(
          icon: Icons.groups_rounded,
          label: 'Watch party',
          onTap: () {},
          iconColor: KiroTokens.primary,
        ),
      )));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(iconColour(t, Icons.groups_rounded), KiroTokens.primary);
      expect(t.widget<Icon>(find.byIcon(Icons.groups_rounded)).size, 24);
    });

    testWidgets('1.3x text in a narrow tile does not overflow', (t) async {
      await t.pumpWidget(host(
        SizedBox(
          width: 72,
          child: WatchActionTile(
              icon: Icons.groups_rounded, label: 'Watch party', onTap: () {}),
        ),
        scale: 1.3,
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('EpisodeCard', () {
    testWidgets('locked row: number column, Episode n, faint padlock',
        (t) async {
      await t.pumpWidget(row(
        ep: Episode(id: 9, order: 9, title: '$show 9'),
        current: Episode(id: 1, order: 1),
      ));
      final number = t.widget<Text>(find.text('9')).style!;
      expect(number.fontFamily, KiroTokens.displayFont);
      expect(number.fontSize, 17);
      expect(number.fontWeight, FontWeight.w700);
      expect(number.color, KiroTokens.onSurfaceVariant);
      expect(find.text('Episode 9'), findsOneWidget);
      expect(find.textContaining(show), findsNothing);
      final lock = t.widget<Icon>(find.byIcon(Icons.lock_rounded));
      expect(lock.size, 18);
      expect(lock.color, KiroTokens.outline);
      expect(find.text('Playing'), findsNothing);
    });

    testWidgets('current row: surface fill, brand bar, Playing, no lock',
        (t) async {
      final ep = Episode(id: 1, order: 1, title: '$show 1');
      await t.pumpWidget(row(ep: ep, current: ep));
      expect(find.text('Episode 1'), findsOneWidget);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      final playing = t.widget<Text>(find.text('Playing')).style!;
      expect(playing.color, KiroTokens.primary);
      final bar = find.byKey(const ValueKey('episode-playing-bar'));
      expect(bar, findsOneWidget);
      expect(t.getSize(bar).width, 3);
      expect((t.widget<ColoredBox>(bar)).color, KiroTokens.primary);
      final fill = t.widget<Material>(find
          .descendant(
              of: find.byType(EpisodeCard), matching: find.byType(Material))
          .first);
      expect(fill.color, kKiroPrimarySoft);
    });

    testWidgets('watched but locked: muted title, padlock still shown',
        (t) async {
      await t.pumpWidget(row(
        ep: Episode(id: 4, order: 4, title: 'Episode 4', isWatched: true),
        current: Episode(id: 1, order: 1),
      ));
      expect(t.widget<Text>(find.text('Episode 4')).style!.color,
          KiroTokens.onSurfaceVariant);
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
    });

    testWidgets('unlocked and watched (ad-free window): tick, no padlock',
        (t) async {
      final ads = Get.put<AdsService>(_QuietAds());
      ads.adFreeUntil.value = DateTime.now().add(const Duration(minutes: 30));
      await t.pumpWidget(row(
        ep: Episode(id: 4, order: 4, title: 'Episode 4', isWatched: true),
        current: Episode(id: 1, order: 1),
      ));
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      expect(iconColour(t, Icons.check_rounded), KiroTokens.onSurfaceVariant);
    });

    testWidgets('filler caption in warning', (t) async {
      await t.pumpWidget(row(
        ep: Episode(id: 5, order: 5, title: 'Beach', isFiller: true),
      ));
      expect(find.text('Beach'), findsOneWidget);
      expect(
          t.widget<Text>(find.text('Filler')).style!.color, AppColors.warning);
    });

    testWidgets('tapping the row loads that episode (Review Focus 1)',
        (t) async {
      var taps = 0;
      await t.pumpWidget(row(
        ep: Episode(id: 9, order: 9, title: 'Episode 9'),
        onTap: () => taps++,
      ));
      await t.tap(find.text('Episode 9'));
      expect(taps, 1);
      await t.tap(find.text('9'));
      expect(taps, 2);
    });

    testWidgets('long title at 1.3x in 360 px stays in the 68 px row',
        (t) async {
      final ep = Episode(
          id: 1,
          order: 1234,
          title: 'An extremely long episode title ' * 4,
          isFiller: true);
      await t.pumpWidget(row(ep: ep, current: ep, scale: 1.3, width: 360));
      expect(t.takeException(), isNull);
    });

    testWidgets('no redAccent anywhere in the row', (t) async {
      await t.pumpWidget(row(
        ep: Episode(id: 9, order: 9, title: 'Episode 9'),
        current: Episode(id: 1, order: 1),
      ));
      // Opaque comparison: the old padlock was redAccent at 80% alpha.
      int? rgb(Color? c) => c == null ? null : c.toARGB32() | 0xFF000000;
      for (final icon in t.widgetList<Icon>(find.byType(Icon))) {
        expect(rgb(icon.color), isNot(rgb(Colors.redAccent)));
      }
    });
  });
}

/// Review Focus 1: every rewritten control below the player calls what it
/// called before. The view wires these to the controller; the tests pin which
/// callback each tap reaches and with what.
void viewControlCases() {
  Server server(String id, String label) =>
      Server(id: id, serverId: id, label: label, type: 'sub');

  group('ServerPillRow', () {
    testWidgets(
        'sub, dub, raw in order; tap selects that server; selected '
        'pill is white', (t) async {
      final sub1 = server('s1', '1');
      final dub1 = server('d1', '1');
      final raw1 = server('r1', '1');
      Server? picked;
      await t.pumpWidget(host(ServerPillRow(
        sub: [sub1],
        dub: [dub1],
        raw: [raw1],
        isSelected: (s) => s.id == 'd1',
        onSelected: (s) => picked = s,
      )));
      final labels = t
          .widgetList<KiroPill>(find.byType(KiroPill))
          .map((p) => p.label)
          .toList();
      expect(labels, ['Sub 1', 'Dub 1', 'Raw 1']);
      final pills = t.widgetList<KiroPill>(find.byType(KiroPill)).toList();
      expect(pills.every((p) => p.filled), isTrue);
      expect(pills.map((p) => p.selected), [false, true, false]);
      await t.tap(find.text('Raw 1'));
      expect(picked, same(raw1));
      await t.tap(find.text('Sub 1'));
      expect(picked, same(sub1));
    });
  });

  group('ServerPillRow, Hindi catalogue', () {
    testWidgets('a label that names its language carries no Dub prefix',
        (t) async {
      // Every Hindi server arrives in the dub list.
      final multi = server('Server 1', 'Server 1');
      final hindi = server('Server 2', 'Server 2 Hindi');
      final sub = server('Server 3', 'Server 3 Japanese (Sub)');
      Server? picked;
      await t.pumpWidget(host(ServerPillRow(
        sub: const [],
        dub: [multi, hindi, sub],
        raw: const [],
        isSelected: (s) => s.id == 'Server 2',
        onSelected: (s) => picked = s,
      )));
      final pills = t.widgetList<KiroPill>(find.byType(KiroPill)).toList();
      expect(pills.map((p) => p.label),
          ['Dub Server 1', 'Server 2 Hindi', 'Server 3 Japanese (Sub)']);
      expect(pills.map((p) => p.selected), [false, true, false]);
      // The pill that is on screen at this width; the row scrolls to the rest.
      await t.tap(find.text('Dub Server 1'));
      expect(picked, same(multi));
    });
  });

  group('ServerRowNote', () {
    const line = 'No Hindi audio for this episode right now';

    testWidgets('one quiet line in the caption style', (t) async {
      await t.pumpWidget(host(const ServerRowNote(text: line)));
      final text = t.widget<Text>(find.text(line));
      expect(text.style, kKiroCaption);
      expect(
          t.widget<Icon>(find.byType(Icon)).color, KiroTokens.onSurfaceVariant);
      // Starts where the first pill does.
      expect(t.getTopLeft(find.byType(Icon)).dx, 16);
    });

    testWidgets('wraps on a narrow phone at a large text size', (t) async {
      await t.pumpWidget(
          host(const ServerRowNote(text: line), width: 240, scale: 1.6));
      expect(t.takeException(), isNull);
      expect(find.text(line), findsOneWidget);
    });
  });

  group('ListTogglePills', () {
    testWidgets('Filler and Auto skip toggle their own switch', (t) async {
      var filler = 0, skip = 0;
      await t.pumpWidget(host(ListTogglePills(
        fillerOn: true,
        autoSkipOn: false,
        onToggleFiller: () => filler++,
        onToggleAutoSkip: () => skip++,
      )));
      expect(
          t.widget<KiroPill>(find.widgetWithText(KiroPill, 'Filler')).selected,
          isTrue);
      expect(
          t
              .widget<KiroPill>(find.widgetWithText(KiroPill, 'Auto skip'))
              .selected,
          isFalse);
      await t.tap(find.text('Filler'));
      expect((filler, skip), (1, 0));
      await t.tap(find.text('Auto skip'));
      expect((filler, skip), (1, 1));
    });
  });

  group('EpisodeNavRow', () {
    testWidgets('Prev and Next load their own episode', (t) async {
      final prev = Episode(id: 2, order: 2);
      final next = Episode(id: 4, order: 4);
      final loaded = <Episode>[];
      await t.pumpWidget(host(EpisodeNavRow(
        prev: prev,
        next: next,
        onEpisode: loaded.add,
      )));
      await t.tap(find.text('Next E4'));
      await t.tap(find.text('Prev E2'));
      expect(loaded, [same(next), same(prev)]);
    });

    testWidgets('a missing neighbour has no button', (t) async {
      await t.pumpWidget(host(EpisodeNavRow(
        next: Episode(id: 2, order: 2),
        onEpisode: (_) {},
      )));
      expect(find.textContaining('Prev'), findsNothing);
      expect(find.text('Next E2'), findsOneWidget);
    });

    testWidgets(
        'toggles plus both buttons at 1.3x in 360 px scroll, not '
        'overflow', (t) async {
      await t.pumpWidget(host(
        EpisodeNavRow(
          prev: Episode(id: 1199, order: 1199),
          next: Episode(id: 1201, order: 1201),
          onEpisode: (_) {},
          toggles: ListTogglePills(
            fillerOn: false,
            autoSkipOn: false,
            onToggleFiller: () {},
            onToggleAutoSkip: () {},
          ),
        ),
        width: 360,
        scale: 1.3,
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('EpisodeListHeaderBar', () {
    testWidgets('grid and sort taps; labels follow state', (t) async {
      var grid = 0, sort = 0;
      await t.pumpWidget(host(EpisodeListHeaderBar(
        count: '9',
        grid: false,
        ascending: false,
        onToggleGrid: () => grid++,
        onToggleSort: () => sort++,
      )));
      expect(find.text('Episodes'), findsOneWidget);
      expect(t.widget<Text>(find.text('9')).style!.color,
          KiroTokens.onSurfaceVariant);
      expect(find.bySemanticsLabel('Show as grid'), findsOneWidget);
      expect(iconColour(t, Icons.grid_view_rounded), KiroTokens.onSurface);
      await t.tap(find.byIcon(Icons.grid_view_rounded));
      expect(grid, 1);
      final sortPill = t.widget<KiroPill>(find.byType(KiroPill));
      expect(sortPill.label, 'Newest');
      expect(sortPill.filled, isTrue);
      expect(sortPill.trailing, Icons.arrow_drop_down_rounded);
      await t.tap(find.text('Newest'));
      expect(sort, 1);
    });

    testWidgets('fits 360 px at 1.3x with a long count', (t) async {
      await t.pumpWidget(host(
        EpisodeListHeaderBar(
          count: '1200 / 1200',
          grid: true,
          ascending: true,
          onToggleGrid: () {},
          onToggleSort: () {},
        ),
        width: 360,
        scale: 1.3,
      ));
      expect(t.takeException(), isNull);
      expect(find.text('Oldest'), findsOneWidget);
      expect(find.bySemanticsLabel('Show as list'), findsOneWidget);
    });
  });

  testWidgets('EpisodeListHeaderBar fits the 280 px rail at 1.3x', (t) async {
    await t.pumpWidget(host(
      EpisodeListHeaderBar(
        count: '1200 / 1200',
        grid: false,
        ascending: false,
        onToggleGrid: () {},
        onToggleSort: () {},
      ),
      width: 280,
      scale: 1.3,
    ));
    expect(t.takeException(), isNull);
    expect(find.text('Newest'), findsOneWidget);
  });

  group('EpisodeListHeaderBar in the landscape rail', () {
    // Sideways the episode rail is 280 (an S25, 832 dp) to ~293 (915 dp)
    // wide. The controls had a fixed 70% of it and the title read
    // "Episod… 11".
    for (final kiro in [false, true]) {
      for (final width in [280.0, 293.0]) {
        testWidgets(
            '${kiro ? 'Mugen Pro' : 'classic'}: the title is whole at '
            '$width, the controls fit and work', (t) async {
          var grid = 0, sort = 0;
          final bar = EpisodeListHeaderBar(
            count: '11',
            grid: false,
            ascending: false,
            onToggleGrid: () => grid++,
            onToggleSort: () => sort++,
          );
          await t.pumpWidget(
              host(kiro ? KiroScope(child: bar) : bar, width: width));
          expect(t.takeException(), isNull);
          final title = t.renderObject<RenderParagraph>(find.text('Episodes'));
          expect(title.didExceedMaxLines, isFalse,
              reason: 'Episodes is cut off');
          final titleRect = t.getRect(find.text('Episodes'));
          final countRect = t.getRect(find.text('11'));
          final sortRect = t.getRect(find.byType(KiroPill));
          expect(countRect.left, greaterThanOrEqualTo(titleRect.right));
          expect(sortRect.right, lessThanOrEqualTo(width));
          await t.tap(find.byIcon(Icons.grid_view_rounded));
          await t.tap(find.text('Newest'));
          expect((grid, sort), (1, 1));
        });
      }
    }

    testWidgets('large text: the controls keep their share, no overflow',
        (t) async {
      await t.pumpWidget(host(
        EpisodeListHeaderBar(
          count: '1200 / 1200',
          grid: false,
          ascending: false,
          onToggleGrid: () {},
          onToggleSort: () {},
        ),
        width: 280,
        scale: 2,
      ));
      expect(t.takeException(), isNull);
      final row = 280 - 16 - 8;
      final controls = t.getRect(find.byType(FittedBox).last);
      expect(controls.width, greaterThanOrEqualTo(row * 0.4 - 0.5));
      expect(controls.right, lessThanOrEqualTo(280));
    });
  });

  group('EpisodeGridTile', () {
    Widget tile(Episode ep,
            {bool playing = false, bool vip = false, VoidCallback? onTap}) =>
        host(SizedBox(
          width: 70,
          height: 64,
          child: EpisodeGridTile(
              episode: ep, playing: playing, vip: vip, onTap: onTap ?? () {}),
        ));

    testWidgets('locked: Space Grotesk 17/700 number, faint padlock; tap loads',
        (t) async {
      var taps = 0;
      await t.pumpWidget(tile(Episode(id: 9, order: 9), onTap: () => taps++));
      final n = t.widget<Text>(find.text('9')).style!;
      expect((n.fontFamily, n.fontSize, n.fontWeight),
          (KiroTokens.displayFont, 17.0, FontWeight.w700));
      expect(t.widget<Icon>(find.byIcon(Icons.lock_rounded)).color,
          KiroTokens.outline);
      await t.tap(find.byType(EpisodeGridTile));
      expect(taps, 1);
    });

    testWidgets('playing: off-white outline and brand underline', (t) async {
      await t.pumpWidget(tile(Episode(id: 1, order: 1), playing: true));
      final underline = find.byKey(const ValueKey('grid-playing-underline'));
      expect(underline, findsOneWidget);
      expect(t.getSize(underline).height, 2);
      final shape = t
          .widget<Material>(find
              .descendant(
                  of: find.byType(EpisodeGridTile),
                  matching: find.byType(Material))
              .first)
          .shape as RoundedRectangleBorder;
      expect(shape.side.color, KiroTokens.primary);
      expect(shape.side.width, 1);
      expect(shape.borderRadius, KiroTokens.borderSm);
    });

    testWidgets('filler caption in warning; VIP has no padlock', (t) async {
      await t.pumpWidget(
          tile(Episode(id: 3, order: 3, isFiller: true), vip: true));
      expect(
          t.widget<Text>(find.text('Filler')).style!.color, AppColors.warning);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      expect(find.byIcon(Icons.lock_open_rounded), findsNothing);
    });
  });

  group('DownloadPickerSheet', () {
    final uri = Uri.parse('https://example.com/v.m3u8');
    final master = HlsMaster(
      variants: [
        HlsVariant(bandwidth: 800000, uri: uri, name: '480p'),
        HlsVariant(bandwidth: 1600000, uri: uri, name: '720p'),
        HlsVariant(bandwidth: 3200000, uri: uri, name: '1080p'),
      ],
      audios: const [],
    );

    Color? chipFill(WidgetTester t, String label) {
      final chip = find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first;
      return (t.widget<Container>(chip).decoration as BoxDecoration).color;
    }

    testWidgets(
        'the picked quality is the selected Mugen Pro chip; Download is the '
        'primary-container action', (t) async {
      await t.pumpWidget(host(DownloadPickerSheet(
        master: master,
        durationSeconds: 0,
        onConfirm: (_, __) {},
      )));
      // The middle quality is picked to begin with.
      expect(chipFill(t, '720p'), KiroTokens.inverseSurface);
      expect(t.widget<Text>(find.text('720p')).style!.color,
          KiroTokens.inverseOnSurface);
      expect(chipFill(t, '480p'), KiroTokens.surfaceContainer);
      expect(t.widget<Text>(find.text('480p')).style!.color,
          KiroTokens.onSurfaceVariant);
      expect(t.widget<Text>(find.text('Download episode')).style!.color,
          KiroTokens.onSurface);

      final download = t.widget<ButtonStyleButton>(find.ancestor(
          of: find.text('Download'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      expect(download.style!.backgroundColor!.resolve(<WidgetState>{}),
          KiroTokens.primaryContainer);
      expect(download.style!.foregroundColor!.resolve(<WidgetState>{}),
          KiroTokens.onPrimaryContainer);

      await t.tap(find.text('1080p'));
      await t.pump();
      await t.pump(KiroTokens.stateChange);
      expect(chipFill(t, '1080p'), KiroTokens.inverseSurface);
      expect(chipFill(t, '720p'), KiroTokens.surfaceContainer);
      // Every chip is a 44 dp target.
      expect(t.getSize(find.widgetWithText(KiroPill, '480p')).height, 44);
    });
  });
}
