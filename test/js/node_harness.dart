import 'dart:convert';
import 'dart:io';

/// Runs one of the Node harnesses in this directory on a script string and
/// hands back the JSON it prints.
///
/// The app injects two JavaScript strings into somebody else's player page.
/// A Dart test can only read such a string; these harnesses RUN it, against a
/// stand-in page, with no dependency beyond a `node` on the PATH. Where there
/// is none the behaviour tests skip themselves ([nodeMissing]) and the string
/// tests are all that is left.
final String? nodeMissing = () {
  try {
    final found = Process.runSync('node', ['--version']);
    if (found.exitCode == 0) return null;
    return 'node --version exited ${found.exitCode}';
  } on ProcessException catch (e) {
    return 'node is not on the PATH (${e.message})';
  }
}();

Future<Map<String, dynamic>> runNodeHarness(String harnessFile, String script,
    {List<String> only = const []}) async {
  final dir = Directory.systemTemp.createTempSync('kiro_js_harness');
  try {
    final scriptFile = File('${dir.path}${Platform.pathSeparator}script.js')
      ..writeAsStringSync(script);
    // `flutter test` runs with the package root as the working directory.
    final run = await Process.run(
        'node',
        [
          'test/js/$harnessFile',
          scriptFile.path,
          if (only.isNotEmpty) only.join(','),
        ],
        stdoutEncoding: utf8, stderrEncoding: utf8);
    if (run.exitCode != 0) {
      throw StateError('$harnessFile exited ${run.exitCode}: ${run.stderr}');
    }
    return jsonDecode(run.stdout as String) as Map<String, dynamic>;
  } finally {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // A temp file the OS still holds; it is in the temp directory.
    }
  }
}
