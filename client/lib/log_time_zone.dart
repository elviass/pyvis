import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

/// The saved ID is independent of the offset at the time of a particular event.
class LogTimeZone {
  static const system = LogTimeZone._('system');
  static const utc = LogTimeZone._('UTC');
  static const _names = {
    'system': '跟随系统',
    'UTC': '协调世界时',
    'Asia/Shanghai': '北京时间',
    'Asia/Hong_Kong': '香港',
    'Asia/Taipei': '台北',
    'Asia/Tokyo': '东京',
    'Asia/Singapore': '新加坡',
    'Europe/London': '伦敦',
    'Europe/Berlin': '柏林',
    'America/New_York': '纽约',
    'America/Los_Angeles': '洛杉矶',
    'Australia/Sydney': '悉尼',
  };

  static final _locations = _load();
  static Map<String, tz.Location> _load() {
    data.initializeTimeZones();
    return tz.timeZoneDatabase.locations;
  }

  static Iterable<String> get ids => {..._names.keys, ...(_locations.keys.toList()..sort())};
  final String id;
  const LogTimeZone._(this.id);
  factory LogTimeZone(Object? id) {
    if (id == 'UTC') return utc;
    if (id is! String || id == 'system' || !_locations.containsKey(id)) return system;
    return LogTimeZone._(id);
  }

  String get label => id == 'system'
      ? '跟随系统'
      : _names.containsKey(id)
          ? '${_names[id]} · $id'
          : id;

  DateTime _convert(DateTime time) => switch (id) {
        'system' => time.toLocal(),
        'UTC' => time.toUtc(),
        _ => tz.TZDateTime.from(time, _locations[id]!),
      };

  static String _pad(int value, [int width = 2]) => value.toString().padLeft(width, '0');

  String offset(DateTime time) => _offsetText(_convert(time).timeZoneOffset);

  static String _offsetText(Duration offset) {
    final minutes = offset.inMinutes;
    return 'UTC${minutes < 0 ? '-' : '+'}${_pad(minutes.abs() ~/ 60)}:${_pad(minutes.abs() % 60)}';
  }

  String format(DateTime? time) {
    if (time == null) return '—';
    final t = _convert(time);
    return '${_pad(t.year, 4)}-${_pad(t.month)}-${_pad(t.day)} '
        '${_pad(t.hour)}:${_pad(t.minute)}:${_pad(t.second)}.${_pad(t.millisecond, 3)} ${_offsetText(t.timeZoneOffset)}';
  }
}
