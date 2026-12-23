import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Whether [error] is the network being the network, rather than a bug.
///
/// These still go to Crashlytics -- a spike in them is worth seeing -- but as
/// non-fatals, so they do not masquerade as crashes.
bool isConnectivityNoise(Object error) {
  if (error is TimeoutException ||
      error is SocketException ||
      error is HttpException ||
      error is TlsException ||
      error is NetworkImageLoadException) {
    return true;
  }

  if (error is DioException) {
    switch (error.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.badCertificate:
      case DioExceptionType.cancel:
        return true;
      case DioExceptionType.badResponse:
        // The server answered, just not with a success. Ours failing is our
        // problem to fix, so 4xx stays fatal; 5xx and 429 are the backend
        // having a moment.
        final code = error.response?.statusCode ?? 0;
        return code >= 500 || code == 429;
      case DioExceptionType.unknown:
        // Dio wraps the real cause; the socket errors underneath are the
        // common case.
        final inner = error.error;
        return inner is SocketException ||
            inner is HttpException ||
            inner is TlsException ||
            inner is TimeoutException;
    }
  }

  // `package:http`'s ClientException, matched by name. It is the failure the
  // Firebase and googleapis clients raise -- "ClientException with
  // SocketException: Failed host lookup" -- and it reached us as a *fatal*
  // crash because `http` is not a direct dependency and the type is not in
  // scope here. Adding the dependency to name one class in one `is` check is a
  // worse trade than this comparison.
  if (error.runtimeType.toString() == 'ClientException') return true;

  return false;
}

/// Whether [error] is get_storage tripping over its own file handle.
///
/// GetStorage flushes the whole box to `GetStorage.gs` on every write, on a
/// fire-and-forget future the package never exposes. When two of those
/// overlap on the same RandomAccessFile dart:io throws "An async operation is
/// currently pending" (or "lock failed" from the FCM background isolate
/// sharing the file), and it surfaces here as an unhandled async error --
/// 100+ users a week counted as crashes for an app that never died. The
/// in-memory value is already set and the next write re-flushes the entire
/// box, so a lost flush recovers itself. Non-fatal, kept visible.
bool isStorageNoise(Object error) {
  if (error is! FileSystemException) return false;
  final path = error.path ?? '';
  if (!path.endsWith('.gs') && !path.contains('GetStorage')) return false;
  final message = error.message;
  return message.contains('async operation is currently pending') ||
      message.contains('lock failed') ||
      (error.osError?.message.contains('locked') ?? false);
}

/// A short, stable name for what kind of thing [error] is.
///
/// Two errors sharing a kind should be worth reading as one issue. Plain
/// `runtimeType` is too coarse for the wrappers -- every platform channel
/// failure in the app is a `PlatformException` -- so those carry their code.
String crashKind(Object error) {
  if (error is PlatformException) {
    return _sanitize('PlatformException_${error.code}');
  }
  if (error is DioException) {
    return _sanitize('DioException_${error.type.name}');
  }
  return _sanitize(error.runtimeType.toString());
}

/// Frame identifiers only: generics and dots would confuse the VM stack parser
/// that reads what we synthesize below.
String _sanitize(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
  return cleaned.isEmpty ? 'UnknownError' : cleaned;
}

/// A stack trace Crashlytics can group by.
///
/// `FirebaseCrashlytics.recordError` replaces a null or empty stack with
/// `StackTrace.current`, which is whatever line called it -- for us, the one
/// handler in `main.dart`. So every async error that arrived without a stack
/// collapsed into a single issue blamed on that line, no matter what it was.
/// The console showed 337 events a day under the title "TimeoutException
/// loading a CachedNetworkImageProvider"; the events inside were the onboarding
/// video failing to decode. The count was real and the name was fiction.
///
/// When there is a real stack, use it. When there is not, hand over one
/// synthetic frame naming the error, so the grouping key is what broke instead
/// of where we happened to report it.
StackTrace groupableStack(Object error, StackTrace? stack) {
  if (stack != null && stack.toString().trim().isNotEmpty) return stack;
  return StackTrace.fromString(
      '#0      ${crashKind(error)}.unhandledAsyncError '
      '(package:suraj_anime/unhandled_async_error.dart:1:1)');
}

/// Records [error] as a non-fatal, from a catch block that handled it.
///
/// The handlers in `main.dart` only see what nobody caught. A catch that shows
/// a notice and carries on is right for the user and silent for the dashboard
/// -- the anime-detail page's "Could not load this title" catch swallowed a
/// FormatException whose message was the entire diagnosis: that the payload
/// was HTML, and which url had fetched it. [what] names the operation, and the
/// error's own message rides along in `reason` and `information`, because
/// Crashlytics does not reliably surface a Dart exception's message on the
/// issue itself and a report that cannot be read is a rumour.
///
/// Not awaited by callers, and never throws: a reporter that fails inside a
/// catch block would turn a handled error into an unhandled one. Same debug
/// and web gate as `_reportCrashes`.
void recordNonFatal(Object error, StackTrace? stack, {required String what}) {
  if (kIsWeb || kDebugMode) return;
  try {
    unawaited(FirebaseCrashlytics.instance
        .recordError(
          error,
          groupableStack(error, stack),
          reason: '$what: $error',
          information: ['$what: $error'],
          fatal: false,
        )
        .catchError((_) {}));
  } catch (_) {
    // Firebase not initialised, or a platform channel with no platform. The
    // error being reported was already handled; nothing to do here.
  }
}

/// Crashlytics caps a custom key's value at 1KB; anything longer is dropped
/// outright, so a description that overruns is worse than no description.
const int _kCrashKeyLimit = 1000;

String fitCrashKey(String raw) {
  final flat = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= _kCrashKeyLimit) return flat;
  return '${flat.substring(0, _kCrashKeyLimit - 1)}…';
}

/// A render object's class and identity, readable in a release build.
///
/// [describeIdentity] cannot be used here: it goes through [objectRuntimeType],
/// whose only assignment lives inside an `assert`, so in a release build it
/// returns the literal `<optimized out>`. `runtimeType` itself survives -- the
/// release build is not run with `--obfuscate` -- so read it directly.
String describeRenderObject(RenderObject object) =>
    '${object.runtimeType}#${shortHash(object)}';

/// The numbers that say *why* a layout threw, as plain text.
///
/// Same trap as above, one level deeper: `Constraints.toString()` builds its
/// description inside an `assert`, so every constraint in a release crash
/// report reads `Instance of 'SliverConstraints'`. These fields are ordinary
/// doubles and stringify everywhere, so format them by hand.
///
/// For the "Infinity or NaN toInt" family `scrollOffset` is the whole
/// diagnosis: it is the value being divided by an extent the framework has
/// already proven to be positive.
String describeConstraints(Constraints constraints) {
  if (constraints is SliverConstraints) {
    return 'SliverConstraints('
        'scrollOffset: ${constraints.scrollOffset}, '
        'precedingScrollExtent: ${constraints.precedingScrollExtent}, '
        'viewportMainAxisExtent: ${constraints.viewportMainAxisExtent}, '
        'remainingPaintExtent: ${constraints.remainingPaintExtent}, '
        'crossAxisExtent: ${constraints.crossAxisExtent})';
  }
  if (constraints is BoxConstraints) {
    return 'BoxConstraints('
        'minWidth: ${constraints.minWidth}, '
        'maxWidth: ${constraints.maxWidth}, '
        'minHeight: ${constraints.minHeight}, '
        'maxHeight: ${constraints.maxHeight})';
  }
  return constraints.runtimeType.toString();
}

/// Crashlytics custom keys describing *where* a framework error happened.
///
/// The "Unsupported operation: Infinity or NaN toInt" family is thrown from
/// inside `performLayout` — `scrollOffset ~/ itemExtent` on a viewport whose
/// scroll offset has gone non-finite. Every frame of every one of those
/// reports is pure framework: `getMinChildIndexForScrollOffset` ←
/// `RenderViewport.performLayout` ← `drawFrame`. Not one app frame, so
/// Crashlytics can say the app broke but never which screen did it, and three
/// releases of guards (the window, the carousel, the episode pane) each fixed
/// a source without being able to prove which sources were left.
///
/// [FlutterErrorDetails.informationCollector] is the missing half. For a
/// layout failure `RenderObject._reportException` yields two
/// `DiagnosticableTreeNode`s, both wrapping the render object that threw, and
/// `_constraints` is assigned before `performLayout` runs -- so the node's
/// `value` is the offending sliver and it still knows what it was asked to fit
/// into.
///
/// The 14.10.07 version of this read those nodes with `toString()` and shipped
/// `Instance of 'DiagnosticableTreeNode'` to production for a release, because
/// every description in `package:flutter/foundation`'s diagnostics --
/// `DiagnosticsNode.toString`, `toStringShallow`, `Diagnosticable.toString`,
/// `objectRuntimeType` -- is built inside an `assert` and compiled out of a
/// release build. Nothing in the diagnostics tree can be trusted here; read
/// fields off the object instead.
///
/// Never throws: the collector is arbitrary framework code running inside a
/// crash handler.
Map<String, String> flutterErrorKeys(FlutterErrorDetails details) {
  final keys = <String, String>{};

  final context = details.context?.toDescription();
  if (context != null && context.trim().isNotEmpty) {
    keys['flutter_error_context'] = fitCrashKey(context);
  }

  final library = details.library;
  if (library != null && library.trim().isNotEmpty) {
    keys['flutter_error_library'] = fitCrashKey(library);
  }

  try {
    final information = details.informationCollector?.call();
    for (final node in information ?? const <DiagnosticsNode>[]) {
      final value = node.value;
      if (value is! RenderObject) continue;
      // Both nodes carry the same render object; the first is enough.
      keys['flutter_error_render'] = fitCrashKey(describeRenderObject(value));
      try {
        // `RenderObject.constraints` is @protected, meaning "subclasses set
        // this, nobody else should depend on it". Reading it is exactly the
        // point here: it is the number the layout threw on, and the report is
        // worthless without it.
        // ignore: invalid_use_of_protected_member
        final constraints = value.constraints;
        keys['flutter_error_constraints'] =
            fitCrashKey(describeConstraints(constraints));
      } on StateError {
        // Threw before it was ever laid out; there are no constraints to read.
      }
      break;
    }
  } catch (_) {
    // A diagnostics node that cannot describe itself is not worth a crash
    // inside the crash handler.
  }

  return keys;
}

/// A key for "this is the same failure as last frame".
///
/// Deliberately coarse: the exception's runtime type and message, the phase it
/// was thrown in, and the library. Two frames of the same poisoned scroll
/// position share it; a different screen breaking does not.
String crashSignature(FlutterErrorDetails details) {
  final context = details.context?.toDescription() ?? '';
  return '${details.exception.runtimeType}|${details.exception}|'
      '$context|${details.library ?? ''}';
}

/// Lets each distinct failure describe itself once.
///
/// A viewport whose `ScrollPosition.pixels` has gone NaN does not throw once:
/// `applyContentDimensions` clamps the offset against NaN and keeps it there,
/// so `performLayout` throws again on the very next frame, and every frame
/// after that. The Crashlytics logs on those events show the same error
/// arriving every ~30ms. Setting three custom keys per throw would put 90
/// platform-channel round trips a second on the main thread of an app that is
/// already failing — an ANR bolted onto a crash. The first frame carries the
/// whole diagnosis anyway.
class CrashAnnotationBudget {
  CrashAnnotationBudget({this.limit = 32});

  /// How many distinct signatures to remember. A crash loop whose message
  /// carries a changing number would otherwise grow this set for as long as
  /// the app survives.
  final int limit;

  final Set<String> _seen = <String>{};

  int get trackedSignatures => _seen.length;

  /// Whether [signature] should be described. True the first time only.
  bool allow(String signature) {
    if (_seen.contains(signature)) return false;
    if (_seen.length >= limit) _seen.clear();
    _seen.add(signature);
    return true;
  }
}
