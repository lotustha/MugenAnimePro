import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:get/get.dart';
import 'package:html/parser.dart' as html_parser;

class VideoPageController extends GetxController {
  var m3u8Link = ''.obs; // Observable variable to hold the .m3u8 link

  final Dio dio = Dio();

  @override
  void onInit() {
    fetchM3u8Link("https://anivid.my/watch?v=289&sv=1");
    super.onInit();
  }

  Future<String?> fetchM3u8Link(String url) async {
    String baseUrl = "https://gg3.";
    try {
      // Send a GET request to the URL
      final response = await dio.get(url);

      if (response.statusCode == 200) {
        // Parse the HTML response
        var document = html_parser.parse(response.data);

        // Find the script tag that contains the JWPlayer configuration
        var scriptTags = document.querySelectorAll('script');
        for (var script in scriptTags) {
          if (script.text.contains('jwplayer')) {
            // Extract the JavaScript code
            String scriptContent = script.text;
            List<String> scriptList = scriptContent.split("'||||||");
            if (scriptList.isNotEmpty) {
              scriptContent = scriptList.last;
              scriptList = scriptContent.split("|var'");
              if (scriptList.isNotEmpty) {
                scriptContent = scriptList.first;
                scriptList = scriptContent.split("|");

                int length = scriptList.length;
                baseUrl +=
                    "${scriptList[length - 5]}.${scriptList[length - 6]}/${scriptList[length - 7]}/${scriptList[length - 8]}/${scriptList[length - 9]}.${scriptList[length - 10]}";
                log(baseUrl);
              }
            }

            // Extract the first found .m3u8 link
          }
        }
      }
    } catch (e) {
      print('Error fetching .m3u8 link: $e');
    }
    return null; // Return null if no link is found or an error occurs
  }

  void fetchVideoLink(String url) async {
    m3u8Link.value = await fetchM3u8Link(url) ?? '';
  }
}
