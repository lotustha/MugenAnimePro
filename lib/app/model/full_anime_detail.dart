import 'dart:convert';

import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/season.dart';

class Anime {
  final String title;
  final String japaneseTitle;
  final String imageUrl;
  final String watchUrl;
  final String ageRating;
  final String quality;
  final int subbedEpisodes;
  final int dubbedEpisodes;
  final int totalEpisodes;
  final String type;
  final String duration;
  final String status;
  final String aired;
  final String premiered;
  final double malScore;
  final List<String> genres;
  final String studio;
  final List<String> producers;
  List<Episode?>? watchedEpisode;
  List<Server?>? serverList;
  List<Season?>? seasonList;
  final String synopsis;
  final int shareCount;
  final String watch2getherUrl;

  /// The backend marks adult (18+) titles. Absent (older servers) or
  /// malformed means false.
  final bool isAdult;

  /// Whether [isAdult] is an answer at all. False only for a copy read back
  /// from storage that was saved before the flag existed: its `false` says
  /// nothing, so whoever opens such a copy asks the catalogue first.
  final bool adultKnown;

  Anime({
    required this.title,
    required this.japaneseTitle,
    required this.imageUrl,
    required this.watchUrl,
    required this.ageRating,
    required this.quality,
    required this.subbedEpisodes,
    required this.dubbedEpisodes,
    required this.totalEpisodes,
    required this.type,
    required this.duration,
    required this.status,
    required this.aired,
    required this.premiered,
    required this.malScore,
    required this.genres,
    required this.studio,
    required this.producers,
    this.watchedEpisode, // Nullable
    this.serverList, // Nullable
    this.seasonList, // Nullable
    required this.synopsis,
    required this.shareCount,
    required this.watch2getherUrl,
    this.isAdult = false,
    this.adultKnown = true,
  });

  /// Reads the backend's `isAdult`: true, 1, "true" or "1" are adult;
  /// anything else, missing included, is not.
  static bool parseIsAdult(Object? raw) => switch (raw) {
        bool b => b,
        num n => n == 1,
        String s => const {'true', '1'}.contains(s.trim().toLowerCase()),
        _ => false,
      };

  /// See [SmallAnimeDetail.empty] -- same purpose, for the full detail.
  factory Anime.empty() => Anime(
        title: '',
        japaneseTitle: '',
        imageUrl: '',
        watchUrl: '',
        ageRating: '',
        quality: '',
        subbedEpisodes: 0,
        dubbedEpisodes: 0,
        totalEpisodes: 0,
        type: '',
        duration: '',
        status: '',
        aired: '',
        premiered: '',
        malScore: 0,
        genres: const [],
        studio: '',
        producers: const [],
        synopsis: '',
        shareCount: 0,
        watch2getherUrl: '',
      );

  factory Anime.fromJson(Map<String, dynamic> json) {
    return Anime(
      // For String types, default to an empty string ''
      title: json['title'] ?? '',
      japaneseTitle: json['japanese_title'] ?? '',
      imageUrl: json['image_url'] ?? '',
      watchUrl: json['watch_url'] ?? '',
      ageRating: json['age_rating'] ?? '',
      quality: json['quality'] ?? '',
      type: json['type'] ?? '',
      duration: json['duration'] ?? '',
      status: json['status'] ?? '',
      aired: json['aired'] ?? '',
      premiered: json['premiered'] ?? '',
      studio: json['studio'] ?? '',
      synopsis: json['synopsis'] ?? '',
      watch2getherUrl: json['watch2gether_url'] ?? '',
      isAdult: parseIsAdult(json['isAdult']),
      adultKnown: json.containsKey('isAdult'),

      // For numeric types, default to 0 or 0.0
      subbedEpisodes: json['subbed_episodes'] ?? 0,
      dubbedEpisodes: json['dubbed_episodes'] ?? 0,
      totalEpisodes: json['total_episodes'] ?? 0,
      shareCount: json['share_count'] ?? 0,
      malScore: (json['mal_score'] as num?)?.toDouble() ?? 0.0,

      // For List types, default to an empty list []
      genres: List<String>.from(json['genres'] ?? []),
      producers: List<String>.from(json['producers'] ?? []),

      // Your existing logic for nullable lists is correct
      watchedEpisode: json['episodes'] != null
          ? List<Episode?>.from(
              json['episodes'].map((x) => Episode.fromJson(x)))
          : null,
      serverList: json['serverList'] != null
          ? List<Server?>.from(
              json['serverList'].map((x) => Server.fromJson(x)))
          : null,
      seasonList: json['seasonList'] != null
          ? List<Season?>.from(
              json['seasonList'].map((x) => Season.fromJson(x)))
          : null,
    );
  }

  setWatchEpisode(Episode episode) {
    watchedEpisode?.add(episode);
  }

  removeWatchEpisode(Episode episode) {
    watchedEpisode?.remove(episode);
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'japanese_title': japaneseTitle,
      'image_url': imageUrl,
      'watch_url': watchUrl,
      'age_rating': ageRating,
      'quality': quality,
      'subbed_episodes': subbedEpisodes,
      'dubbed_episodes': dubbedEpisodes,
      'total_episodes': totalEpisodes,
      'type': type,
      'duration': duration,
      'status': status,
      'aired': aired,
      'premiered': premiered,
      'mal_score': malScore,
      'genres': genres,
      'studio': studio,
      'producers': producers,
      'episodes': watchedEpisode?.map((episode) => episode?.toJson()).toList(),
      'serverList': serverList?.map((server) => server?.toJson()).toList(),
      'seasonList': seasonList?.map((season) => season?.toJson()).toList(),
      'synopsis': synopsis,
      'share_count': shareCount,
      'watch2gether_url': watch2getherUrl,
      // Left out while unknown, so a stored copy stays "never asked".
      if (adultKnown) 'isAdult': isAdult,
    };
  }

  /// This title with [isAdult] as the catalogue just answered it. The lists
  /// are shared with the original, not copied.
  Anime withAdult(bool isAdult) => Anime(
        title: title,
        japaneseTitle: japaneseTitle,
        imageUrl: imageUrl,
        watchUrl: watchUrl,
        ageRating: ageRating,
        quality: quality,
        subbedEpisodes: subbedEpisodes,
        dubbedEpisodes: dubbedEpisodes,
        totalEpisodes: totalEpisodes,
        type: type,
        duration: duration,
        status: status,
        aired: aired,
        premiered: premiered,
        malScore: malScore,
        genres: genres,
        studio: studio,
        producers: producers,
        watchedEpisode: watchedEpisode,
        serverList: serverList,
        seasonList: seasonList,
        synopsis: synopsis,
        shareCount: shareCount,
        watch2getherUrl: watch2getherUrl,
        isAdult: isAdult,
      );

  @override
  String toString() => jsonEncode(toJson());
}
