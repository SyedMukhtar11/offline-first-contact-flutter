// Prints line coverage for the data and domain layers from coverage/lcov.info.
//
//   flutter test --coverage && dart run tool/coverage_summary.dart
import 'dart:io';

void main() {
  final file = File('coverage/lcov.info');
  if (!file.existsSync()) {
    stderr.writeln('coverage/lcov.info not found. Run `flutter test --coverage`.');
    exitCode = 1;
    return;
  }

  final totals = <String, List<int>>{
    'data': [0, 0],
    'domain': [0, 0],
    'presentation': [0, 0],
    'core': [0, 0],
  };
  String? layer;
  for (final line in file.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll(r'\', '/');
      layer = path.contains('/data/')
          ? 'data'
          : path.contains('/domain/')
              ? 'domain'
              : path.contains('/presentation/')
                  ? 'presentation'
                  : path.contains('/core/')
                      ? 'core'
                      : null;
    } else if (line.startsWith('DA:') && layer != null) {
      final hits = int.parse(line.substring(3).split(',')[1]);
      totals[layer]![0] += 1;
      if (hits > 0) totals[layer]![1] += 1;
    }
  }

  totals.forEach((name, counts) {
    final pct = counts[0] == 0 ? 0 : counts[1] * 100 / counts[0];
    stdout.writeln(
      '${name.padRight(13)} ${pct.toStringAsFixed(1).padLeft(5)}%  '
      '(${counts[1]}/${counts[0]} lines)',
    );
  });
}
