import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/VideoController/controllers/video_controller_controller.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// A control bar drawn over a video: its white text and icons and the black
/// fade under them are content, not page chrome.
class VideoControllerView extends StatelessWidget {
  const VideoControllerView({super.key});

  @override
  Widget build(BuildContext context) {
    final videoController = Get.put(VideoControllerController());

    return Obx(
      () => Positioned(
        bottom: 10,
        left: 0,
        right: 0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.black.withOpacity(0.5),
                Colors.black.withOpacity(0.0),
              ],
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: Icon(
                      videoController.isPlaying.value
                          ? Icons.pause
                          : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    onPressed: videoController.togglePlayPause,
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.replay_10, color: Colors.white),
                        onPressed: () => videoController.skip(-10),
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward_10, color: Colors.white),
                        onPressed: () => videoController.skip(10),
                      ),
                    ],
                  ),
                ],
              ),
              Slider(
                value: videoController.currentPosition.value,
                min: 0,
                max: videoController.totalDuration.value,
                onChanged: (value) {
                  videoController.currentPosition.value = value;
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(videoController.currentPosition.value),
                    style: const TextStyle(color: Colors.white),
                  ),
                  Text(
                    _formatDuration(videoController.totalDuration.value),
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('Subtitles:',
                      style: TextStyle(color: Colors.white)),
                  DropdownButton<String>(
                    // The open menu is a sheet, not a scrim.
                    dropdownColor: AppColors.surfaceElevated,
                    value: videoController.selectedSubtitle.value,
                    items: videoController.subtitleLanguages.map((subtitle) {
                      return DropdownMenuItem(
                        value: subtitle,
                        child: Text(subtitle,
                            style: const TextStyle(color: Colors.white)),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) videoController.changeSubtitle(value);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDuration(double seconds) {
    int hrs = (seconds / 3600).floor();
    int mins = ((seconds % 3600) / 60).floor();
    int secs = (seconds % 60).floor();
    return '$hrs:$mins:$secs';
  }
}
