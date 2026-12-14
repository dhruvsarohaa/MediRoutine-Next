// Date helpers matching the Foundation `Calendar` behaviour used by the Swift app.

DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime addCalendarDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// Whole calendar days from [from] to [to] (start of day to start of day), like
/// `Calendar.dateComponents([.day], from: startOfDay, to: startOfDay)` in `Models.swift:107-113`.
int calendarDaysBetween(DateTime from, DateTime to) {
  final a = DateTime.utc(from.year, from.month, from.day);
  final b = DateTime.utc(to.year, to.month, to.day);
  return b.difference(a).inDays;
}

/// `Calendar.date(byAdding: .month, value: n, to: d)`: clamps to the last day of the target
/// month (Jan 31 + 1 month = Feb 28/29), unlike `DateTime(y, m + n, d)` which rolls over.
DateTime addMonths(DateTime d, int months) {
  final monthIndex = d.month - 1 + months;
  final year =
      d.year +
      (monthIndex ~/ 12) -
      (monthIndex < 0 && monthIndex % 12 != 0 ? 1 : 0);
  final month = monthIndex % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(
    year,
    month,
    d.day > lastDay ? lastDay : d.day,
    d.hour,
    d.minute,
    d.second,
    d.millisecond,
    d.microsecond,
  );
}

/// Today's date at [hour]:[minute], like `Calendar.date(bySettingHour:minute:second:of:)`.
DateTime atTimeOn(DateTime day, int hour, int minute) =>
    DateTime(day.year, day.month, day.day, hour, minute);

DateTime? parseDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
