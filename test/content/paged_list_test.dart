import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart'
    as manga;
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/paged_list.dart';

Widget _host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

const _retryText = 'Couldn’t load more · Retry';

void main() {
  group('PagedFooter', () {
    testWidgets('loading: a brand spinner, no retry', (tester) async {
      await tester.pumpWidget(_host(PagedFooter(loading: true, onRetry: () {})));
      final spinner = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator));
      expect(spinner.color, AppColors.brand);
      expect(find.text(_retryText), findsNothing);
    });

    testWidgets('loading wins over an error', (tester) async {
      await tester.pumpWidget(_host(
          PagedFooter(loading: true, error: Object(), onRetry: () {})));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(_retryText), findsNothing);
    });

    testWidgets('error: a white retry with a muted icon that calls onRetry',
        (tester) async {
      var retries = 0;
      await tester.pumpWidget(_host(PagedFooter(
          loading: false, error: Object(), onRetry: () => retries++)));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final text = tester.widget<Text>(find.text(_retryText));
      expect(text.style?.color, AppColors.text);
      expect(text.style?.color, isNot(AppColors.brand));
      final icon = tester.widget<Icon>(find.byIcon(Icons.refresh));
      expect(icon.color, AppColors.textMuted);

      await tester.tap(find.text(_retryText));
      expect(retries, 1);
    });

    // The app's theme makes a TextButton brand red. White text alone leaves
    // the press, hover and focus tint red.
    testWidgets('error, under the app theme: nothing about the retry is brand',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
          theme: darkTheme,
          home: Scaffold(
              body: Center(
                  child: PagedFooter(
                      loading: false, error: Object(), onRetry: () {})))));
      final button = find.bySubtype<TextButton>();
      expect(button, findsOneWidget);
      final ink = tester.widget<InkWell>(
          find.descendant(of: button, matching: find.byType(InkWell)));
      for (final state in [
        WidgetState.pressed,
        WidgetState.hovered,
        WidgetState.focused,
      ]) {
        final tint = ink.overlayColor!.resolve({state})!;
        expect(tint.withValues(alpha: 1), AppColors.text, reason: '$state');
        expect(tint.a, lessThan(0.2), reason: '$state');
      }
      final text = tester.widget<RichText>(find.descendant(
          of: find.text(_retryText), matching: find.byType(RichText)));
      expect(text.text.style?.color, AppColors.text);
      final icon = tester.widget<RichText>(find.descendant(
          of: find.byIcon(Icons.refresh), matching: find.byType(RichText)));
      expect(icon.text.style?.color, AppColors.textMuted);
    });

    testWidgets('neither: no spinner and no text', (tester) async {
      await tester
          .pumpWidget(_host(PagedFooter(loading: false, onRetry: () {})));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Text), findsNothing);
      expect(find.byIcon(Icons.refresh), findsNothing);
    });
  });

  group('LoadMoreListener', () {
    Widget list(VoidCallback onLoadMore) => _host(LoadMoreListener(
          onLoadMore: onLoadMore,
          child: ListView.builder(
            itemCount: 40,
            itemExtent: 100,
            itemBuilder: (_, i) => Text('row $i'),
          ),
        ));

    testWidgets('quiet far from the end, calls near it', (tester) async {
      var calls = 0;
      await tester.pumpWidget(list(() => calls++));
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
      expect(calls, 0);

      await tester.drag(find.byType(ListView), const Offset(0, -2900));
      await tester.pump();
      expect(calls, greaterThan(0));
    });

    testWidgets('ignores a horizontal list', (tester) async {
      var calls = 0;
      await tester.pumpWidget(_host(LoadMoreListener(
        onLoadMore: () => calls++,
        child: SizedBox(
          height: 100,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: 6,
            itemExtent: 200,
            itemBuilder: (_, i) => Text('cell $i'),
          ),
        ),
      )));
      await tester.drag(find.byType(ListView), const Offset(-600, 0));
      await tester.pump();
      expect(calls, 0);
    });
  });

  test('the manga screens get the same two widgets through the export', () {
    expect(manga.PagedFooter == PagedFooter, isTrue);
    expect(manga.LoadMoreListener == LoadMoreListener, isTrue);
  });
}
