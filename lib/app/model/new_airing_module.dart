/// title : ""
/// image : ""
/// time : ""
/// episode : ""

class NewAiringModel {
  String? _title;
  String? _image;
  String? _time;
  String? _episode;

  String? get title => _title;

  String? get image => _image;

  String? get time => _time;

  String? get episode => _episode;

  NewAiringModel(
      {String? title, String? image, String? time, String? episode}) {
    _title = title;
    _image = image;
    _time = time;
    _episode = episode;
  }

  NewAiringModel.fromJson(dynamic json) {
    _title = json['title'];
    _image = json['image'];
    _time = json['time'];
    _episode = json['episode'];
  }

  Map<String, dynamic> toJson() {
    var map = <String, dynamic>{};
    map['title'] = _title;
    map['image'] = _image;
    map['time'] = _time;
    map['episode'] = _episode;
    return map;
  }
}
