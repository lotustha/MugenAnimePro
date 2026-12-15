import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/video_page_controller.dart';

class VideoPageView extends GetView<VideoPageController> {
  const VideoPageView({super.key});

  @override
  Widget build(BuildContext context) {
    final VideoPageController controller = Get.put(VideoPageController());
    controller.fetchVideoLink('https://anivid.my/watch?v=289&sv=1');

    return Scaffold(
      appBar: AppBar(
        title: Text('Video Page'),
      ),
      body: Center(
        child: Obx(() {
          if (controller.m3u8Link.isEmpty) {
            return CircularProgressIndicator();
          } else if (controller.m3u8Link.value.isEmpty) {
            return Text('No .m3u8 link found.');
          } else {
            return Text('M3U8 Link: ${controller.m3u8Link.value}');
          }
        }),
      ),
    );
  }
}
