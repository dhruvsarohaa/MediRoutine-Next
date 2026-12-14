import '../core/util/dates.dart';

enum DoseRepeat {
  daily('Daily'),
  alternateDays('Alternate Days'),
  weekly('Weekly'),
  specificDays('Specific Days');

  const DoseRepeat(this.label);
  final String label;
}

/// A wall-clock dose repeats on calendar days, including across daylight saving changes.
class DoseRecurrence {
  DoseRecurrence({
    required this.repeat,
    required DateTime startDate,
    Iterable<int> weekdays = const [],
  }) : startDate = startOfDay(startDate),
       _weekdays = _weekdayMask(weekdays);

  const DoseRecurrence.daily()
    : repeat = DoseRepeat.daily,
      startDate = null,
      _weekdays = 0;

  DoseRecurrence._(this.repeat, this.startDate, this._weekdays);

  final DoseRepeat repeat;
  final DateTime? startDate;
  final int _weekdays;

  static int _weekdayMask(Iterable<int> days) {
    var mask = 0;
    for (final day in days) {
      if (day >= DateTime.monday && day <= DateTime.sunday) mask |= 1 << day;
    }
    return mask;
  }

  Iterable<int> get weekdays sync* {
    for (var day = DateTime.monday; day <= DateTime.sunday; day++) {
      if (_weekdays & (1 << day) != 0) yield day;
    }
  }

  bool includes(DateTime date) {
    final start = startDate;
    final elapsed = start == null ? 0 : calendarDaysBetween(start, date);
    if (elapsed < 0) return false;
    return switch (repeat) {
      DoseRepeat.daily => true,
      DoseRepeat.alternateDays => start != null && elapsed.isEven,
      DoseRepeat.weekly ||
      DoseRepeat.specificDays => _weekdays & (1 << date.weekday) != 0,
    };
  }

  Map<String, dynamic> toJson() => {
    'repeat': repeat.name,
    if (startDate case final date?) 'startDate': date.toIso8601String(),
    if (_weekdays != 0) 'weekdays': weekdays.toList(),
  };

  factory DoseRecurrence.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const DoseRecurrence.daily();
    final repeat =
        DoseRepeat.values
            .where((value) => value.name == json['repeat'])
            .firstOrNull ??
        DoseRepeat.daily;
    final days = json['weekdays'];
    return DoseRecurrence._(
      repeat,
      parseDate(json['startDate']),
      days is List ? _weekdayMask(days.whereType<int>()) : 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DoseRecurrence &&
      other.repeat == repeat &&
      other.startDate == startDate &&
      other._weekdays == _weekdays;

  @override
  int get hashCode => Object.hash(repeat, startDate, _weekdays);
}
