import 'package:get/get.dart';
import 'package:suraj_anime/app/model/genera.dart';

class FilterAnimeController extends GetxController {
  var selectedType = ''.obs; // For type selection (single selection)
  var selectedStatus = ''.obs; // For status selection (single selection)
  var selectedSeasons =
      <String>[].obs; // For season selection (multi-selection)
  var selectedLanguages =
      <String>[].obs; // For language selection (multi-selection)
  var selectedSort = 'Default'.obs; // For sort selection (single selection)
  var selectedYears = <String>[].obs; // For year selection (multi-selection)
  var selectedGenres = <String>[].obs; // For genre selection (multi-selection)

  final Map<String, String> genresMap = Genres.globalGenresMap;
  List<String> get genres => genresMap.keys.toList();

  final Map<String, String> typesMap = {
    'All': '',
    'Movie': '1',
    'TV Series': '2',
    'OVA': '3',
    'ONA': '4',
    'Special': '5',
    'Music': '6',
  };
  List<String> get types => typesMap.keys.toList();
  List<String> get typesValues => typesMap.values.toList();
  final Map<String, String> statusesMap = {
    'All': '',
    'Finished Airing': '1',
    'Currently Airing': '2',
    'Not Yet Aired': '3',
  };
  List<String> get statuses => statusesMap.keys.toList();
  List<String> get statusesValues => statusesMap.values.toList();
  // Mapping for seasons
  final Map<String, String> seasonsMap = {
    'All': '',
    'Spring': '1',
    'Summer': '2',
    'Fall': '3',
    'Winter': '4',
  };

  // Extracting keys and values for display and processing
  List<String> get seasons => seasonsMap.keys.toList();
  List<String> get seasonValues => seasonsMap.values.toList();

  final List<String> languages = [
    'sub', 'dub', // Add more languages if needed
  ];

  final Map<String, String> sortOptionsMap = {
    'Default': 'default',
    'Recently Updated': 'recently_updated',
    'Recently Added': 'recently_added',
    'A-Z': 'name_az',
    'Most Watched': 'Most Watched',
    'score': 'Score',
    'released date': 'Released Date',
  };

  List<String> get sortOptions => sortOptionsMap.keys.toList();
  List<String> get availableSortOptions => sortOptions;

  final List<String> years = List.generate(
          DateTime.now().year - 2000 + 1, (index) => (2000 + index).toString())
      .reversed
      .toList();
}
