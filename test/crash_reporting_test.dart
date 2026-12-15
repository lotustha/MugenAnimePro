import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_crashlytics/src/utils.dart' as crashlytics_utils;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';

void main() {
  group('isConnectivityNoise', () {
    test('the network being the network is not a crash', () {
      expect(isConnectivityNoise(TimeoutException('slow')), isTrue);
      expect(isConnectivityNoise(const SocketException('no route')), isTrue);
      expect(
          isConnectivityNoise(DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.connectionError,
          )),
          isTrue);
    });

    test('a 4xx is ours to fix, a 5xx is the backend having a moment', () {
      DioException withStatus(int code) => DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: RequestOptions(), statusCode: code),
          );
      expect(isConnectivityNoise(withStatus(404)), isFalse);
      expect(isConnectivityNoise(withStatus(429)), isTrue);
      expect(isConnectivityNoise(withStatus(503)), isTrue);
    });

    test('a ClientException is the network too, matched by name', () {
      // package:http is not a direct dependency, so the type cannot be named
      // in an `is` check inside crash_reporting.dart -- and until it was
      // matched this way it counted as a fatal crash.
      expect(isConnectivityNoise(ClientException()), isTrue);
    });

    test('a real bug stays fatal', () {

      expect(isConnectivityNoise(StateError('bad state')), isFalse);
      expect(
          isConnectivityNoise(
              PlatformException(code: 'VideoError', message: 'codec')),
          isFalse);
    });
  });

  group('crashKind', () {
    test('wrappers carry what actually broke', () {
      expect(crashKind(PlatformException(code: 'VideoError')),
          'PlatformException_VideoError');
      expect(
          crashKind(DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.receiveTimeout,
          )),
          'DioException_receiveTimeout');
    });

    test('anything else is named by its type', () {
      expect(crashKind(StateError('x')), 'StateError');
    });

    test('is always a legal frame identifier', () {
      expect(crashKind(PlatformException(code: 'a b.c-d')),
          'PlatformException_a_b_c_d');
    });
  });

  group('groupableStack', () {
    test('a real stack is passed through untouched', () {
      final real = StackTrace.current;
      expect(groupableStack(StateError('x'), real), same(real));
    });

    test('an absent stack becomes one frame naming the error', () {
      for (final stack in [null, StackTrace.fromString('')]) {
        final result = groupableStack(PlatformException(code: 'VideoError'), stack);
        expect(result.toString(), contains('PlatformException_VideoError'));
      }
    });

    // The whole point: Crashlytics groups by the frames it parses out of the
    // stack. A synthetic frame it cannot parse would be dropped, and every
    // error would collapse into one issue again.
    test('the synthetic frame survives the parser Crashlytics uses', () {
      final elements = crashlytics_utils.getStackTraceElements(
          groupableStack(PlatformException(code: 'VideoError'), null));

      expect(elements, isNotEmpty);
      expect(elements.first['class'], 'PlatformException_VideoError');
      expect(elements.first['method'], 'unhandledAsyncError');
    });

    test('different errors get different grouping keys', () {
      String key(Object error) =>
          crashlytics_utils.getStackTraceElements(groupableStack(error, null))
              .first
              .toString();

      expect(key(PlatformException(code: 'VideoError')),
          isNot(key(PlatformException(code: 'channel-error'))));
      expect(key(StateError('x')), isNot(key(TimeoutException('y'))));
    });
  });

  group('describeConstraints', () {
    // This is the half of the reporter that release mode used to eat. Every
    // description in package:flutter's diagnostics -- DiagnosticsNode.toString,
    // toStringShallow, Diagnosticable.toString, objectRuntimeType -- is built
    // inside an `assert`, so in a release build they all collapse to
    // "Instance of '...'". Asserts are ON under `flutter test`, which is
    // exactly why the old version passed its tests and still shipped
    // "Instance of 'DiagnosticableTreeNode'" to production. These read fields.

    test('a sliver says what offset it was asked to lay out at', () {
      const constraints = SliverConstraints(
        axisDirection: AxisDirection.down,
        growthDirection: GrowthDirection.forward,
        userScrollDirection: ScrollDirection.idle,
        scrollOffset: double.nan,
        precedingScrollExtent: 0,
        overlap: 0,
        remainingPaintExtent: 800,
        crossAxisExtent: 360,
        crossAxisDirection: AxisDirection.right,
        viewportMainAxisExtent: 800,
        remainingCacheExtent: 1050,
        cacheOrigin: 0,
      );

      final described = describeConstraints(constraints);

      // scrollOffset is the whole diagnosis: the extent it gets divided by has
      // already been proven positive by the framework, so a non-finite result
      // can only have come from here.
      expect(described, contains('scrollOffset: NaN'));
      expect(described, contains('viewportMainAxisExtent: 800.0'));
    });

    test('a box says its bounds', () {
      expect(
        describeConstraints(
            const BoxConstraints(maxWidth: 360, maxHeight: 640)),
        allOf(contains('maxWidth: 360.0'), contains('maxHeight: 640.0')),
      );
    });

    test('an unbounded box reads as infinity, not as a blank', () {
      expect(describeConstraints(const BoxConstraints()),
          contains('maxHeight: Infinity'));
    });
  });

  group('flutterErrorKeys', () {
    FlutterErrorDetails layoutFailure({InformationCollector? collector}) =>
        FlutterErrorDetails(
          exception: UnsupportedError('Infinity or NaN toInt'),
          library: 'rendering library',
          context: ErrorDescription('during performLayout()'),
          informationCollector: collector,
        );

    test('names the phase and the library the error came from', () {
      final keys = flutterErrorKeys(layoutFailure());

      expect(keys['flutter_error_context'], contains('performLayout'));
      expect(keys['flutter_error_library'], 'rendering library');
    });

    testWidgets('carries the render object and the constraints it threw on',
        (tester) async {
      // `RenderObject._reportException` hands the collector two
      // DiagnosticableTreeNodes, both wrapping the render object that threw,
      // and `_constraints` is assigned before performLayout runs -- so the
      // node's value is the offending sliver and it still knows what it was
      // asked to fit into. This reproduces that shape with a real one.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(slivers: [
          SliverFixedExtentList(
            itemExtent: 68,
            delegate: SliverChildBuilderDelegate(
              (context, index) => const SizedBox(),
              childCount: 3,
            ),
          ),
        ]),
      ));
      final sliver = tester.renderObject(find.byType(SliverFixedExtentList));

      final keys = flutterErrorKeys(layoutFailure(
        collector: () => [
          sliver.toDiagnosticsNode(
              name: 'The following RenderObject was being processed',
              style: DiagnosticsTreeStyle.shallow),
        ],
      ));

      expect(
          keys['flutter_error_render'], contains('RenderSliverFixedExtentList'));
      expect(keys['flutter_error_constraints'], contains('scrollOffset: 0.0'));
    });

    test('a node carrying something other than a render object is skipped', () {
      // The old version called toString() on whatever came through, which in
      // release is the literal "Instance of 'DiagnosticableTreeNode'". Nothing
      // is better than that.
      final keys = flutterErrorKeys(layoutFailure(
        collector: () => [ErrorDescription('just prose')],
      ));

      expect(keys.containsKey('flutter_error_render'), isFalse);
      expect(keys.containsKey('flutter_error_constraints'), isFalse);
    });

    test('stays inside the 1KB Crashlytics allows a key value', () {
      final huge = FlutterErrorDetails(
        exception: StateError('x'),
        context: ErrorDescription('c' * 4000),
        informationCollector: () => [ErrorDescription('i' * 8000)],
      );

      for (final value in flutterErrorKeys(huge).values) {
        expect(value.length, lessThanOrEqualTo(1000));
      }
    });

    test('an information collector that throws costs nothing', () {
      final hostile = FlutterErrorDetails(
        exception: StateError('x'),
        informationCollector: () => throw StateError('collector blew up'),
      );

      expect(() => flutterErrorKeys(hostile), returnsNormally);
      expect(flutterErrorKeys(hostile).containsKey('flutter_error_render'),
          isFalse);
    });

    test('an error with nothing to say gets no empty keys', () {
      // `library` defaults to 'Flutter framework' and is worth keeping; the
      // absent context and collector must not become blank keys beside it.
      expect(flutterErrorKeys(FlutterErrorDetails(exception: StateError('x'))),
          {'flutter_error_library': 'Flutter framework'});
    });
  });

  group('CrashAnnotationBudget', () {
    test('annotates a signature once, not once per frame', () {
      // A poisoned ScrollPosition throws from performLayout on every frame --
      // 30 platform-channel round trips a second would be its own ANR.
      final budget = CrashAnnotationBudget();

      expect(budget.allow('NaN|performLayout'), isTrue);
      expect(budget.allow('NaN|performLayout'), isFalse);
      expect(budget.allow('NaN|performLayout'), isFalse);
    });

    test('a different failure still gets described', () {
      final budget = CrashAnnotationBudget();
      budget.allow('NaN|performLayout');

      expect(budget.allow('RangeError|build'), isTrue);
    });

    test('a churning signature cannot grow without bound', () {
      final budget = CrashAnnotationBudget(limit: 4);
      for (var i = 0; i < 50; i++) {
        budget.allow('sig$i');
      }

      expect(budget.trackedSignatures, lessThanOrEqualTo(4));
    });
  });

  group('crashSignature', () {
    test('the same failure twice is the same signature', () {
      FlutterErrorDetails details() => FlutterErrorDetails(
            exception: UnsupportedError('Infinity or NaN toInt'),
            library: 'rendering library',
            context: ErrorDescription('during performLayout()'),
          );

      expect(crashSignature(details()), crashSignature(details()));
    });

    test('a different phase is a different signature', () {
      expect(
        crashSignature(FlutterErrorDetails(
            exception: StateError('x'),
            context: ErrorDescription('during performLayout()'))),
        isNot(crashSignature(FlutterErrorDetails(
            exception: StateError('x'),
            context: ErrorDescription('building Foo')))),
      );
    });
  });
}

/// Stands in for `package:http`'s exception of the same name, which
/// [isConnectivityNoise] matches by runtime type name because the package is
/// not a direct dependency of this app.
class ClientException implements Exception {}
