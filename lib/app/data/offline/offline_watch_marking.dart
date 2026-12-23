import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// Bridges a played download into the same watched-history records the
/// watch page writes, so history and resume markers stay truthful whether
/// an episode was watched online or offline.
///
/// Identity rules match the online path exactly: the anime keys on
/// `detailUrl`, the episode keys on `episodeLink` (never the order number —
/// see `watchedKeyOf`). Everything else is display data denormalized off
/// the download.
SmallAnimeDetail animeDetailOfDownload(DownloadItem d) => SmallAnimeDetail(
      title: d.animeTitle,
      imageUrl: d.posterUrl,
      detailUrl: d.animeDetailUrl,
      subCount: 0,
    );

Episode episodeOfDownload(DownloadItem d) => Episode(
      title: d.episodeTitle,
      episodeLink: d.episodeLink,
      order: d.episodeNumber,
      isWatched: true,
    );
