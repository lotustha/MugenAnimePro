import 'package:get/get.dart';

class VideoControllerController extends GetxController {
  RxBool isPlaying = false.obs;
  RxDouble currentPosition = 0.0.obs;
  RxDouble totalDuration = 100.0.obs;
  RxList<String> subtitleLanguages = RxList<String>([]);
  RxString selectedSubtitle = ''.obs;

  void togglePlayPause() {
    isPlaying.value = !isPlaying.value;
  }

  void skip(int seconds) {
    currentPosition.value =
        (currentPosition.value + seconds).clamp(0.0, totalDuration.value);
  }

  void changeSubtitle(String subtitleUrl) {
    selectedSubtitle.value = subtitleUrl;
  }
}
