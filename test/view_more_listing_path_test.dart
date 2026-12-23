import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';

/// The "view more" screen appends a page number to whatever link a shelf
/// handed it. Two backend route shapes exist and they are not interchangeable:
///
///   * category archives: `/getCategory/<page>/?s=/category/type/anime/`
///   * `getRecentlyUpdatedAnime()` listings: `/recently-updated?page=<page>`
///
/// The "Recently Updated" shelf moved to the second shape on 2026-08-23 when
/// the backend started filling it from the site's On-Air Series widget. Had
/// its link stayed wrapped in getCategory, the backend would have scraped
/// `<site>/recently-updated/page/N`, which 404s upstream, and the full list
/// would have been an empty grid under a "Failed to load anime" notice.
void main() {
  test('category links keep the getCategory wrapper', () {
    expect(
      ApiServiceProvider.viewMoreListingPath(
          api: '/category/type/anime/', page: 1),
      '/getCategory/1/?s=/category/type/anime/',
    );
    expect(
      ApiServiceProvider.viewMoreListingPath(
          api: '/category/type/anime/?type=movies', page: 3),
      '/getCategory/3/?s=/category/type/anime/?type=movies',
    );
  });

  test('the Recently Updated listing pages with ?page=N', () {
    expect(
      ApiServiceProvider.viewMoreListingPath(api: '/recently-updated', page: 1),
      '/recently-updated?page=1',
    );
    expect(
      ApiServiceProvider.viewMoreListingPath(api: '/recently-updated', page: 2),
      '/recently-updated?page=2',
    );
  });

  test('only an exact route match takes the ?page= shape', () {
    // A category path that merely contains a listing name must not be
    // rerouted; the set is exact-match on purpose.
    expect(
      ApiServiceProvider.viewMoreListingPath(
          api: '/category/type/tv/', page: 1),
      '/getCategory/1/?s=/category/type/tv/',
    );
    expect(
      ApiServiceProvider.viewMoreListingPath(
          api: '/recently-updated/', page: 1),
      '/getCategory/1/?s=/recently-updated/',
    );
  });
}
