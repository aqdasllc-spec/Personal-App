const _weekdaysLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _weekdaysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthsLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _monthsShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String weekdayLong(int weekday) => _weekdaysLong[weekday - 1];
String weekdayShort(int weekday) => _weekdaysShort[weekday - 1];
String monthLong(int month) => _monthsLong[month - 1];
String monthShort(int month) => _monthsShort[month - 1];

String two(int v) => v.toString().padLeft(2, '0');
String timeLabel(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

/// "Friday 6 November"
String dayTitle(DateTime d) =>
    '${weekdayLong(d.weekday)} ${d.day} ${monthLong(d.month)}';

/// "6 Nov 2026"
String dateLabel(DateTime d) => '${d.day} ${monthShort(d.month)} ${d.year}';
