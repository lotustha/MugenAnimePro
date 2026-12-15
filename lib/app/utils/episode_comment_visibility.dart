/// The viewer's "hide comments on episodes" preference.
///
/// One global flag, persisted in GetStorage under [kHideEpisodeCommentsKey]:
/// people who want comments away (spoilers, clutter) want them away
/// everywhere, not per-episode. Anything but a stored `true` means visible —
/// the default, and what every existing install resolves to.
const String kHideEpisodeCommentsKey = 'hideEpisodeComments';

bool episodeCommentsHidden(Object? stored) => stored == true;
