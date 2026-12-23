import 'package:animate_do/animate_do.dart';
import 'package:flutter/material.dart';
import 'package:flutter_countdown_timer/flutter_countdown_timer.dart';
import 'package:suraj_anime/theme/app_color.dart';

import '../app/model/episode.dart';

class NextEpisodeReleaseCounter extends StatelessWidget {
  const NextEpisodeReleaseCounter({
    super.key,
    required this.episode,
  });

  final Episode episode;

  @override
  Widget build(BuildContext context) {
    return FadeInUp(
      child: ListTile(
        enabled: false,
        title: Text(
          "${episode.title} Release Countdown",
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: AppColors.text,
          ),
        ),
        subtitle: Center(
          child: CountdownTimer(
            endTime: int.parse(episode.episodeLink ?? '0') * 1000,
            textStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              color: AppColors.text,
            ),
          ),
        ),
      ),
    );
  }
}
