class Genres {
  Genres({
    String? name,
    String? link,
  }) {
    _name = name;
    _link = link;
  }

  static Map<String, String> globalGenresMap = {
    'Action': '1',
    'Adventure': '2',
    'Cars': '3',
    'Comedy': '4',
    'Dementia': '5',
    'Demons': '6',
    'Mystery': '7',
    'Drama': '8',
    'Ecchi': '9',
    'Fantasy': '10',
    'Game': '11',
    'Harem': '35',
    'Historical': '13',
    'Horror': '14',
    'Isekai': '44',
    'Josei': '43',
    'Kids': '15',
    'Magic': '16',
    'Martial Arts': '17',
    'Mecha': '18',
    'Military': '38',
    'Music': '19',
    'Parody': '20',
    'Police': '39',
    'Psychological': '40',
    'Romance': '22',
    'Samurai': '21',
    'School': '23',
    'Sci-Fi': '24',
    'Seinen': '42',
    'Shoujo': '25',
    'Shoujo Ai': '26',
    'Shounen': '27',
    'Shounen Ai': '28',
    'Slice of Life': '36',
    'Space': '29',
    'Sports': '30',
    'Super Power': '31',
    'Supernatural': '37',
    'Thriller': '41',
    'Vampire': '32',
  };

  static List<String> get globalGenres => globalGenresMap.keys.toList();

  static List<Genres> genresList = [
    {"name": "Action", "link": "/genre/action"},
    {"name": "Adventure", "link": "/genre/adventure"},
    {"name": "Cars", "link": "/genre/cars"},
    {"name": "Comedy", "link": "/genre/comedy"},
    {"name": "Dementia", "link": "/genre/dementia"},
    {"name": "Demons", "link": "/genre/demons"},
    {"name": "Drama", "link": "/genre/drama"},
    {"name": "Ecchi", "link": "/genre/ecchi"},
    {"name": "Fantasy", "link": "/genre/fantasy"},
    {"name": "Game", "link": "/genre/game"},
    {"name": "Harem", "link": "/genre/harem"},
    {"name": "Historical", "link": "/genre/historical"},
    {"name": "Horror", "link": "/genre/horror"},
    {"name": "Isekai", "link": "/genre/isekai"},
    {"name": "Josei", "link": "/genre/josei"},
    {"name": "Kids", "link": "/genre/kids"},
    {"name": "Magic", "link": "/genre/magic"},
    {"name": "Martial Arts", "link": "/genre/marial-arts"},
    {"name": "Mecha", "link": "/genre/mecha"},
    {"name": "Military", "link": "/genre/military"},
    {"name": "Music", "link": "/genre/music"},
    {"name": "Mystery", "link": "/genre/mystery"},
    {"name": "Parody", "link": "/genre/parody"},
    {"name": "Police", "link": "/genre/police"},
    {"name": "Psychological", "link": "/genre/psychological"},
    {"name": "Romance", "link": "/genre/romance"},
    {"name": "Samurai", "link": "/genre/samurai"},
    {"name": "School", "link": "/genre/school"},
    {"name": "Sci-Fi", "link": "/genre/sci-fi"},
    {"name": "Seinen", "link": "/genre/seinen"},
    {"name": "Shoujo", "link": "/genre/shoujo"},
    {"name": "Shoujo Ai", "link": "/genre/shoujo-ai"},
    {"name": "Shounen", "link": "/genre/shounen"},
    {"name": "Shounen Ai", "link": "/genre/shounen-ai"},
    {"name": "Slice of Life", "link": "/genre/slice-of-life"},
    {"name": "Space", "link": "/genre/space"},
    {"name": "Sports", "link": "/genre/sports"},
    {"name": "Super Power", "link": "/genre/super-power"},
    {"name": "Supernatural", "link": "/genre/supernatural"},
    {"name": "Thriller", "link": "/genre/thriller"},
    {"name": "Vampire", "link": "/genre/vampire"},
  ].map((g) => Genres(name: g["name"], link: g["link"])).toList();

  Genres.fromJson(dynamic json) {
    _name = json['name'];
    _link = json['link'];
  }

  String? _name;
  String? _link;

  Genres copyWith({
    String? name,
    String? link,
  }) =>
      Genres(
        name: name ?? _name,
        link: link ?? _link,
      );

  String? get name => _name;

  String? get link => _link;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    map['name'] = _name;
    map['link'] = _link;
    return map;
  }
}
