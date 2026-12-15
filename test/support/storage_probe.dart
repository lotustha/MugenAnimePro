import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

// Helpers for tests that count what reaches disk. Every GetStorage write
// queues one flush of the WHOLE box (two JSON encodes of everything in it),
// so "how many flushes" is the cost these tests pin.

const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');

/// Points `path_provider` at a fresh temp folder and returns its path.
String useTempStorageDir(String name) {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync(name).path;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_pathProvider, (call) async => dir);
  return dir;
}

/// What the box [name] holds on disk right now (not in memory).
Map<String, dynamic> boxOnDisk(String dir, [String name = 'GetStorage']) {
  final file = File('$dir${Platform.pathSeparator}$name.gs');
  final text = file.existsSync() ? file.readAsStringSync() : '';
  return text.isEmpty
      ? <String, dynamic>{}
      : jsonDecode(text) as Map<String, dynamic>;
}

/// Sits in front of a box's flush queue and counts the flushes asked of it.
///
/// It hands them on to the box's own queue, so there is still only one
/// writer per file. With [run] false nothing is handed on: a flush is real
/// file IO, which a fake clock never finishes, and a flush left hanging
/// would block every later one on the same box.
class FlushProbe extends GetQueue {
  FlushProbe._(this._inner, {required this.run});

  final GetQueue _inner;
  final bool run;
  int flushes = 0;

  @override
  Future<T> add<T>(Function job) {
    flushes++;
    return run ? _inner.add<T>(job) : Completer<T>().future;
  }

  /// Completes once every flush asked for so far is on disk.
  Future<void> settled() => boxSettled(_inner);
}

GetQueue _realQueue(GetStorage box) {
  final queue = box.queue;
  return queue is FlushProbe ? queue._inner : queue;
}

/// Completes once everything [queue] was asked to write is on disk.
Future<void> boxSettled(GetQueue queue) async {
  // A write asks for its flush from a microtask; the queue runs in order,
  // so a job added now finishes after every flush before it.
  await pumpEventQueue();
  await queue.add<void>(() async {});
  await pumpEventQueue();
}

/// Counts [box]'s flushes from now on. Undo with [stopProbing].
FlushProbe probeFlushes(GetStorage box, {bool run = true}) {
  final probe = FlushProbe._(_realQueue(box), run: run);
  box.queue = probe;
  return probe;
}

void stopProbing(GetStorage box) => box.queue = _realQueue(box);

/// Empties [box] and waits for that to reach disk.
Future<void> emptyBox(GetStorage box) async {
  await box.erase();
  await boxSettled(_realQueue(box));
}
