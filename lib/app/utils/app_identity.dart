/// The name a person reads: launcher label, wordmark, share texts, the
/// gallery album. Identifiers (the application id, the Dart package, the
/// Firebase project, storage keys) keep their own values and never use this.
const String kAppName = 'Mugen Pro';

/// What a viewer with no usable name of their own is called, next to their
/// comments and in a watch party. Never the email address.
const String kDefaultViewerName = '$kAppName viewer';

/// What [kDefaultViewerName] was before the app was called Mugen Pro, and
/// what the shared backend (and the apps this one was forked from, Kiro and
/// NooN) puts where a name is missing. The server keeps the name each comment and party seat
/// was posted under, and an install that has not updated still posts the
/// first one. Matched, never shown.
const Set<String> _kFormerDefaultViewerNames = {
  'Kiro viewer',
  'Suraj viewer',
  'NooN viewer',
};

/// The name to show for a viewer the server calls [raw].
///
/// A former default name becomes [kDefaultViewerName]. No name at all (null
/// or blank) becomes [whenMissing]: the default name next to a comment, an
/// empty string where the screen leaves a nameless line out. Any other name
/// is the viewer's own and is returned as it came.
String viewerNameOf(Object? raw, {String whenMissing = kDefaultViewerName}) {
  final sent = raw == null ? '' : '$raw';
  final name = sent.trim();
  if (name.isEmpty) return whenMissing;
  if (_kFormerDefaultViewerNames.contains(name)) return kDefaultViewerName;
  return sent;
}

/// The name an account is shown and posts under, from the [profileName] its
/// sign-in carries.
///
/// Never the email address: this is published beside every comment the
/// account posts. An account that saved a former default name as its own
/// goes by [kDefaultViewerName], like one with no name.
String ownViewerName(String? profileName) {
  final name = profileName?.trim() ?? '';
  if (name.contains('@')) return kDefaultViewerName;
  return viewerNameOf(name);
}
