import 'package:flutter_test/flutter_test.dart';
import 'package:lembreai/main.dart' show androidAlarmInstant;
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;
void main() {
  test('UTC preserva o instante contra a regra antiga de São Paulo', () {
    data.initializeTimeZones();
    final instant = DateTime.utc(2026, 12, 7, 17, 46);
    final local = tz.TZDateTime.from(instant, tz.getLocation('America/Sao_Paulo'));
    expect(local.timeZoneOffset, const Duration(hours: -3));
    final old = DateTime.utc(local.year, local.month, local.day, local.hour + 2, local.minute);
    expect(old, instant.subtract(const Duration(hours: 1)));
    final wire = androidAlarmInstant(local);
    expect(wire.location.name, 'UTC');
    expect(wire.millisecondsSinceEpoch, instant.millisecondsSinceEpoch);
    expect(DateTime.utc(wire.year, wire.month, wire.day, wire.hour, wire.minute), instant);
  });
}
