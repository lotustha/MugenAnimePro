/// One app entry from the mugenstream.fun `/api/apps` catalog, used by the
/// "More Apps From Us" section in Settings.
class CatalogApp {
  final String slug;
  final String name;
  final String tagline;
  final String? iconUrl;
  final String pageUrl;

  const CatalogApp({
    required this.slug,
    required this.name,
    required this.tagline,
    required this.iconUrl,
    required this.pageUrl,
  });
}
