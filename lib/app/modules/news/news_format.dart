import 'package:suraj_anime/app/data/content/post.dart';

// What the News page says about a post beyond its own text: how old it is,
// whether it is new, the page's date, and the categories its chips offer.
// Pure functions of the post and the clock, so the tests can fix both.

const _months = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', //
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

/// How long a post counts as new: the lead story's NEW badge.
const Duration kNewsFreshFor = Duration(hours: 24);

/// A post's age in the mock's short form: "just now", "5m ago", "2h ago",
/// "3d ago", "2w ago", then the day it was posted ("DEC 3", with the year
/// when it is not this year's). Null when [when] is null: an undated post
/// shows no age, never a guess.
String? newsAgeLabel(DateTime? when, DateTime now) {
  if (when == null) return null;
  final age = now.difference(when);
  // A device clock a little behind the server's is ordinary.
  if (age.inMinutes < 1) return 'just now';
  if (age.inHours < 1) return '${age.inMinutes}m ago';
  if (age.inDays < 1) return '${age.inHours}h ago';
  if (age.inDays < 7) return '${age.inDays}d ago';
  if (age.inDays < 28) return '${age.inDays ~/ 7}w ago';
  final local = when.toLocal();
  final day = '${_months[local.month - 1]} ${local.day}';
  return local.year == now.toLocal().year ? day : '$day, ${local.year}';
}

/// Whether [when] is under [kNewsFreshFor] old (a clock a few minutes out
/// either way included). False for an undated post.
bool newsIsFresh(DateTime? when, DateTime now) {
  if (when == null) return false;
  final age = now.difference(when);
  return age > const Duration(minutes: -10) && age < kNewsFreshFor;
}

/// The section's date: "DEC 14".
String newsDateLabel(DateTime now) =>
    '${_months[now.month - 1]} ${now.day}';

/// The chips' names, from the categories the [posts] actually carry: Anime,
/// Manga and Simulcast first when they are there, then the rest, the most
/// used first. Empty when no post has a category (the API sends none
/// today): the page then shows no chips at all.
List<String> newsFilters(Iterable<Post> posts, {int max = 8}) {
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final post in posts) {
    for (final c in post.categories) {
      final key = c.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      names.putIfAbsent(key, () => c);
    }
  }
  const lead = ['anime', 'manga', 'simulcast'];
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final ia = lead.indexOf(a), ib = lead.indexOf(b);
      if (ia != ib) {
        if (ia == -1) return 1;
        if (ib == -1) return -1;
        return ia - ib;
      }
      final byCount = counts[b]! - counts[a]!;
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return [for (final k in keys.take(max)) names[k]!];
}

/// Whether [post] belongs under the chip [filter] (null is All).
bool newsMatches(Post post, String? filter) {
  if (filter == null) return true;
  final f = filter.toLowerCase();
  return post.categories.any((c) => c.toLowerCase() == f);
}

/// The lead story's category line: up to two of its categories, in caps,
/// joined by a middle dot ("ANIME · PREMIERE"). Empty when it has none.
String newsCategoryLine(Post post) =>
    post.categories.take(2).map((c) => c.toUpperCase()).join(' · ');

/// Whether a tag reading [category] is drawn in the tertiary accent, as the
/// mock draws ANIME and MANGA (any other is on-surface).
bool newsTagIsAccent(String category) {
  final c = category.trim().toLowerCase();
  return c == 'anime' || c == 'manga';
}
