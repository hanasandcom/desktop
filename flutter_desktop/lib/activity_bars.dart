import 'package:material_ui/material_ui.dart';

class ActivityBars extends StatelessWidget {
  const ActivityBars(this.dates, this.values, {super.key});
  final List<String> dates;
  final List<num> values;
  @override
  Widget build(BuildContext context) {
    final peak = values.fold<num>(1, (a, b) => a > b ? a : b);
    return SizedBox(
        height: 90,
        child: LayoutBuilder(builder: (context, box) {
          final width = (box.maxWidth / values.length)
              .clamp(10.0, double.infinity)
              .toDouble();
          return ListView.builder(
              scrollDirection: Axis.horizontal,
              reverse: true,
              primary: false,
              itemCount: values.length,
              itemExtent: width,
              itemBuilder: (context, index) {
                final i = values.length - 1 - index;
                final n = values[i];
                return Tooltip(
                    message: '${dates[i]} UTC · $n',
                    child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            height: 1 + 89 * (n / peak).clamp(0, 1),
                            color: Theme.of(context).colorScheme.primary)));
              });
        }));
  }
}
