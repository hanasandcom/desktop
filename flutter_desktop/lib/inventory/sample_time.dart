import 'package:material_ui/material_ui.dart';
import '../destinations.dart';

String sampleTime(BuildContext context, DateTime time, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  String two(int n) => n.toString().padLeft(2, '0');
  final clock = '${two(time.hour)}:${two(time.minute)}';
  if (DateUtils.isSameDay(time, today)) return clock;
  if (DateUtils.isSameDay(
      time, DateTime(today.year, today.month, today.day - 1)))
    return '${context.tr("Yesterday", "I går", "Ayer")} $clock';
  return '${two(time.day)}.${two(time.month)}.${two(time.year % 100)} $clock';
}
