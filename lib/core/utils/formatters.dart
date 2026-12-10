String clockLabel(int hour, int minute, {int? second}) {
  final displayHour = hour % 12 == 0 ? 12 : hour % 12;
  final minutes = minute.toString().padLeft(2, '0');
  final seconds = second == null ? '' : ':${second.toString().padLeft(2, '0')}';
  return '$displayHour:$minutes$seconds ${hour < 12 ? 'AM' : 'PM'}';
}

String timeLabel(DateTime value, {bool includeSeconds = false}) => clockLabel(
  value.hour,
  value.minute,
  second: includeSeconds ? value.second : null,
);
String dateLabel(DateTime value) {
  const months = [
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
  return '${value.day} ${months[value.month - 1]} ${value.year}';
}

String durationLabel(Duration value) =>
    '${value.inHours.toString().padLeft(2, '0')}:${(value.inMinutes % 60).toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
